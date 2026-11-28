#!/usr/bin/env python3
"""Build the three processed CSV files from the raw sources.

    python scripts/build_processed.py

Inputs (created by ``scripts/fetch_sources.py``)
------------------------------------------------
* ``data/raw/ntufood/ntufood/generate/data.csv`` - 176 restaurant records.
* ``data/raw/fda/20_2.csv.zip``                  - 食藥署食品營養成分資料集.
  The ~66 MB CSV inside the archive is **streamed** row by row; it is never
  expanded on disk and never fully loaded into memory.
* ``data/raw/sources_manifest.json``             - provenance of both sources.

Outputs
-------
* ``data/processed/restaurants.csv``        - 176 rows, one per NTUFOOD record.
* ``data/processed/genre_map.csv``          - genre -> genre_zh dictionary.
* ``data/processed/nutrition_reference.csv`` - ~89 common Taiwanese ingredients.
* ``data/processed/meals.csv``              - ~93 representative dishes.

Scope / honesty rules baked into this script
--------------------------------------------
* The meal catalogue is **inferred** from the restaurant name and genre.
  It is NOT a restaurant's real menu, and every row says so.
* Every nutrition number is copied from a real FDA row (see
  ``fda_sample_name``); nothing is written from memory.
* Where no exact FDA sample exists, the closest sample is used and the
  ``name_zh`` field carries a ``(...)`` note explaining the approximation.
* Google Maps is not touched: no reviews, no photos, no scraping.
"""

from __future__ import annotations

import argparse
import csv
import json
import statistics
import zipfile
from collections.abc import Iterable
from io import TextIOWrapper
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DATA_DIR = REPO_ROOT / "data"

# --------------------------------------------------------------------------- #
# dictionaries taken verbatim from the upstream NTUFOOD repo (frontend/enum.js)
# --------------------------------------------------------------------------- #
GENRE_ZH = {
    "Bento": "便當菜/快餐",
    "Japanese": "日式料理",
    "HotPot": "小火鍋",
    "Chinese": "中式餐廳",
    "FastFood": "速食",
    "American": "美式餐廳",
    "Italian": "義式料理",
    "Breakfast": "早餐店",
    "Noodles": "麵店",
    "Vegetarian": "素食",
    "BreakfastBrunch": "早午餐",
    "Steak": "牛排館",
    "Ramen": "拉麵店",
    "SouthEastAsian": "東南亞料理",
    "Dessert": "甜點店",
    "LouMei": "滷味",
    "Bar": "酒吧",
    "Cafe": "咖啡廳",
    "Buffet": "自助餐",
    "Indian": "印度",
    "Light": "輕食",
    "Korean": "韓式料理",
    "HongKong": "港式料理",
    "Exotic": "異國料理",
    "French": "法式料理",
}

LOCATION_ZH = {
    "XinshengSouth": "新生南路",
    "Heping118": "118 巷",
    "Gongguan": "公館",
    "School": "校內",
    "Liuzhangli": "六張犁",
    "Shida": "師大",
    "NTUST": "台科大",
    "NTUMed": "醫學院",
}

TAG_COLUMNS = (
    ("OnePerson", "one_person"),
    ("Dating", "dating"),
    ("Gathering", "gathering"),
    ("FastServe", "fast_serve"),
    ("SlowEat", "slow_eat"),
)

# --------------------------------------------------------------------------- #
# ingredient table
#   key, name_zh (with an approximation note when needed), FDA sample name,
#   meal role (staple / protein / veg / sauce)
# --------------------------------------------------------------------------- #
INGREDIENTS: list[tuple[str, str, str, str]] = [
    # ---- 主食 -------------------------------------------------------------
    ("rice_white", "白飯", "白飯", "staple"),
    ("rice_brown", "糙米飯(以五穀米生米乾重近似)", "五穀米", "staple"),
    ("sweet_potato", "地瓜(以紅肉甘藷計)", "紅肉甘藷", "staple"),
    ("potato", "馬鈴薯", "馬鈴薯", "staple"),
    ("taro", "芋頭(以小芋頭計)", "小芋頭(山芋)", "staple"),
    ("corn", "玉米(以甜玉米粒計)", "甜玉米", "staple"),
    ("red_bean", "紅豆", "紅豆", "staple"),
    ("mung_bean", "綠豆", "綠豆", "staple"),
    ("winter_noodle", "冬粉", "冬粉", "staple"),
    ("rice_ball", "白飯糰(以糯米飯糰計)", "糯米飯糰", "staple"),
    ("toast", "吐司(以土司計)", "土司", "staple"),
    ("noodles", "麵條(以乾麵條計)", "乾麵條", "staple"),
    ("spaghetti", "義大利麵(以意麵乾重計)", "意麵", "staple"),
    ("udon", "烏龍麵(以冷凍烏龍麵計)", "冷凍烏龍麵", "staple"),
    ("soba", "蕎麥麵(以濕麵計)", "蕎麥麵(濕)", "staple"),
    ("rice_noodle", "河粉(以埔里米粉計)", "埔里米粉", "staple"),
    ("flour", "麵粉(以全麥麵粉計)", "全麥麵粉", "staple"),
    ("rice_cake", "年糕(以冷藏寧波年糕計)", "冷藏寧波年糕", "staple"),
    ("radish_cake", "蘿蔔糕(以冷藏廣式蘿蔔糕計)", "冷藏廣式蘿蔔糕", "staple"),
    ("pizza", "披薩(以夏威夷披薩計)", "披薩(夏威夷)", "staple"),
    # ---- 蛋白質 -----------------------------------------------------------
    ("chicken_breast", "雞胸肉(以雞里肌肉計)", "里肌肉(肉雞)", "protein"),
    ("chicken_leg", "雞腿(以去皮去骨雞腿計)", "去皮去骨雞腿(肉雞)", "protein"),
    ("chicken_cutlet", "雞排(以肉雞雞排計)", "雞排(肉雞)", "protein"),
    ("pork_chop", "豬排(以豬肩胛排計)", "豬肩胛排", "protein"),
    ("beef_hotpot", "牛肉火鍋片(以牛梅花肉火鍋片計)", "牛梅花肉火鍋片", "protein"),
    ("beef_steak", "牛排(以腓力牛排計)", "腓力牛排", "protein"),
    ("beef_sirloin", "沙朗牛排", "沙朗牛排", "protein"),
    ("beef_shank", "牛腱(以牛後腿肉計)", "牛後腿肉", "protein"),
    ("pork_belly", "豬五花肉(以豬去皮腹脇肉計)", "豬去皮腹脇肉", "protein"),
    ("pork_mince", "豬肉餡(以豬絞肉70%瘦肉率計)", "豬絞肉(70％瘦肉率)", "protein"),
    ("sea_bass", "鯛魚(以台灣鯛魚片清蒸計)", "台灣鯛魚片(清蒸)", "protein"),
    ("salmon", "鮭魚(以大西洋鮭魚台灣養殖計)", "大西洋鮭魚(台灣養殖)", "protein"),
    ("shrimp", "蝦(以白對蝦計)", "白對蝦平均值", "protein"),
    ("clam", "蛤蜊(以文蛤計)", "文蛤", "protein"),
    ("egg", "雞蛋(以白殼蛋計)", "雞蛋(白殼)", "protein"),
    ("tofu", "豆腐(以傳統豆腐計)", "傳統豆腐", "protein"),
    ("dried_tofu", "豆干(以小方豆干計)", "小方豆干", "protein"),
    ("soy_milk", "無糖豆漿(以豆漿(無糖)計)", "豆漿(無糖)", "protein"),
    ("milk", "牛奶(以中脂鮮乳計)", "中脂鮮乳", "protein"),
    ("yogurt", "優酪乳(以低脂濃稠發酵乳計)", "低脂濃稠發酵乳", "protein"),
    ("cheese", "起司(以切片乾酪計)", "切片乾酪", "protein"),
    ("peanut", "花生(以去膜花生仁計)", "去膜花生仁(生)", "protein"),
    # ---- 蔬菜 / 水果 ------------------------------------------------------
    ("cabbage", "高麗菜(以甘藍圓球形計)", "甘藍(圓球形)", "veg"),
    ("bok_choy", "小白菜(以10月取樣之小白菜計)", "小白菜(土植)(10月取樣)", "veg"),
    ("spinach", "菠菜", "菠菜", "veg"),
    ("sweet_potato_leaves", "地瓜葉(以甘藷葉計)", "甘藷葉", "veg"),
    ("tomato", "番茄(以大番茄紅色系計)", "大番茄平均值(紅色系)", "veg"),
    ("onion", "洋蔥(以白洋蔥計)", "白洋蔥", "veg"),
    ("carrot", "胡蘿蔔", "胡蘿蔔", "veg"),
    ("bitter_melon", "苦瓜(以白皮苦瓜計)", "苦瓜(白皮)", "veg"),
    ("loofah", "絲瓜", "絲瓜", "veg"),
    ("pumpkin", "南瓜(以台灣南瓜計)", "台灣南瓜", "veg"),
    ("eggplant", "茄子(以圓茄子計)", "圓茄子", "veg"),
    ("mushroom", "蘑菇(以洋菇計)", "洋菇", "veg"),
    ("shiitake", "香菇(以鮮香菇計)", "香菇(大)", "veg"),
    ("wood_ear", "木耳(以鮮木耳計)", "木耳", "veg"),
    ("kelp", "海帶(以海帶絲計)", "海帶絲", "veg"),
    ("bean_sprout", "豆芽(以綠豆芽計)", "綠豆芽", "veg"),
    ("pea_sprout", "豌豆芽", "豌豆芽", "veg"),
    ("baby_corn", "玉米筍", "玉米筍", "veg"),
    ("edamame", "毛豆(以毛豆仁計)", "毛豆仁", "veg"),
    ("pea", "豌豆(以豌豆仁計)", "豌豆仁", "veg"),
    ("banana", "香蕉(以北蕉計)", "北蕉平均值", "veg"),
    ("apple", "蘋果(以混色平均值計)", "蘋果平均值(混色)", "veg"),
    ("orange", "橘子(以柳橙計)", "柳橙", "veg"),
    ("avocado", "酪梨(以室溫存放3天計)", "酪梨(室溫存放3天)", "veg"),
    ("watermelon", "西瓜(以紅鈴西瓜計)", "紅鈴西瓜", "veg"),
    ("grape", "葡萄(以巨峰葡萄計)", "巨峰葡萄", "veg"),
    ("mango", "芒果(以四季芒果計)", "四季芒果", "veg"),
    # ---- 醬料 / 油脂 / 糖 / 飲料 -----------------------------------------
    ("salad_oil", "沙拉油(以調合植物油計)", "調合植物油", "sauce"),
    ("olive_oil", "橄欖油", "橄欖油", "sauce"),
    ("soy_sauce", "醬油", "醬油", "sauce"),
    ("ketchup", "番茄醬(以蕃茄醬計)", "蕃茄醬", "sauce"),
    ("mayonnaise", "美乃滋(以沙拉醬計)", "沙拉醬", "sauce"),
    ("satay_sauce", "沙茶醬", "沙茶醬", "sauce"),
    ("chili_sauce", "辣椒醬", "辣椒醬", "sauce"),
    ("braising_sauce", "滷汁(以醬油膏近似,鹹份偏高)", "醬油膏", "sauce"),
    ("broth", "高湯(以豬大骨高湯計,未稀釋,鈉為上限估計)", "高湯(豬大骨)", "sauce"),
    ("miso", "味增(以味噌計)", "味噌", "sauce"),
    ("curry_roux", "咖哩塊", "咖哩塊", "sauce"),
    ("sesame_paste", "麻醬", "麻醬", "sauce"),
    ("pasta_sauce", "蕃茄義大利麵醬", "蕃茄義大利麵醬", "sauce"),
    ("sugar", "白砂糖(以方糖計)", "方糖", "sauce"),
    ("honey", "蜂蜜(以春蜜計)", "蜂蜜(春蜜)", "sauce"),
    ("black_coffee", "黑咖啡(以美式咖啡無糖計)", "美式咖啡(無糖)", "sauce"),
    ("green_tea", "無糖綠茶(以綠茶茶湯計)", "綠茶茶湯", "sauce"),
    ("sugary_drink", "含糖飲料(以可樂計)", "可樂", "sauce"),
]

# Notes explaining the portion convention (also copied into the docs).
DRY_STATE_INGREDIENTS = {
    "rice_brown",
    "winter_noodle",
    "noodles",
    "spaghetti",
    "rice_noodle",
    "flour",
}

# --------------------------------------------------------------------------- #
# meal recipes
#   genre, meal name, [(ingredient_key, grams), ...]
# The first meal of every genre is attached to a real NTUFOOD restaurant of
# that genre; the remaining ones are generic for the genre.
# --------------------------------------------------------------------------- #
MEAL_RECIPES: list[tuple[str, str, list[tuple[str, float]]]] = [
    # ---- Bento ------------------------------------------------------------
    ("Bento", "排骨飯", [("rice_white", 200), ("pork_chop", 120), ("cabbage", 60), ("braising_sauce", 15), ("salad_oil", 5)]),
    ("Bento", "雞腿飯", [("rice_white", 200), ("chicken_leg", 130), ("bok_choy", 60), ("soy_sauce", 10), ("salad_oil", 5)]),
    ("Bento", "素食便當", [("rice_white", 200), ("tofu", 80), ("edamame", 40), ("mushroom", 40), ("carrot", 30), ("soy_sauce", 8), ("salad_oil", 5)]),
    ("Bento", "鯖魚便當", [("rice_white", 200), ("salmon", 100), ("cabbage", 50), ("salad_oil", 5)]),
    ("Bento", "滷肉飯", [("rice_white", 200), ("pork_mince", 90), ("bok_choy", 50), ("braising_sauce", 15), ("salad_oil", 3)]),
    # ---- Chinese ----------------------------------------------------------
    ("Chinese", "牛肉炒飯", [("rice_white", 220), ("beef_hotpot", 70), ("egg", 40), ("pea", 40), ("carrot", 30), ("soy_sauce", 10), ("salad_oil", 10)]),
    ("Chinese", "炸醬麵", [("noodles", 90), ("pork_mince", 70), ("bean_sprout", 60), ("soy_sauce", 12), ("salad_oil", 8)]),
    ("Chinese", "宮保雞丁", [("rice_white", 200), ("chicken_breast", 110), ("carrot", 30), ("onion", 30), ("chili_sauce", 10), ("salad_oil", 8)]),
    ("Chinese", "糖醋魚", [("rice_white", 200), ("sea_bass", 120), ("ketchup", 20), ("onion", 30), ("salad_oil", 10)]),
    ("Chinese", "蚵仔煎", [("sweet_potato", 60), ("clam", 80), ("egg", 60), ("spinach", 40), ("salad_oil", 10)]),
    # ---- Japanese ---------------------------------------------------------
    ("Japanese", "炸豬排丼", [("rice_white", 220), ("pork_chop", 120), ("onion", 30), ("soy_sauce", 10), ("salad_oil", 8)]),
    ("Japanese", "親子丼", [("rice_white", 200), ("chicken_breast", 100), ("egg", 60), ("onion", 40), ("soy_sauce", 12), ("salad_oil", 5)]),
    ("Japanese", "牛肉丼", [("rice_white", 200), ("beef_hotpot", 90), ("onion", 50), ("soy_sauce", 12), ("salad_oil", 5)]),
    ("Japanese", "日式咖哩飯", [("rice_white", 200), ("chicken_breast", 100), ("potato", 80), ("carrot", 50), ("onion", 50), ("curry_roux", 40), ("salad_oil", 5)]),
    # ---- Noodles ----------------------------------------------------------
    ("Noodles", "滷肉麵", [("noodles", 90), ("pork_mince", 80), ("bok_choy", 60), ("braising_sauce", 15), ("salad_oil", 5)]),
    ("Noodles", "牛肉麵", [("noodles", 90), ("beef_hotpot", 90), ("bok_choy", 60), ("braising_sauce", 12), ("salad_oil", 5)]),
    ("Noodles", "榨菜肉絲麵", [("noodles", 90), ("pork_chop", 60), ("bok_choy", 50), ("soy_sauce", 10), ("salad_oil", 6)]),
    ("Noodles", "麻醬麵", [("noodles", 90), ("sesame_paste", 25), ("bok_choy", 50), ("salad_oil", 5)]),
    # ---- Ramen ------------------------------------------------------------
    ("Ramen", "豚骨拉麵", [("noodles", 90), ("pork_belly", 60), ("egg", 50), ("bok_choy", 50), ("broth", 200), ("soy_sauce", 5), ("salad_oil", 5)]),
    ("Ramen", "醬油拉麵", [("noodles", 90), ("chicken_breast", 80), ("onion", 40), ("broth", 200), ("soy_sauce", 15), ("salad_oil", 5)]),
    ("Ramen", "味噌拉麵", [("noodles", 90), ("miso", 25), ("corn", 60), ("mushroom", 40), ("broth", 150), ("salad_oil", 5)]),
    ("Ramen", "鹽味拉麵", [("noodles", 90), ("shrimp", 80), ("kelp", 30), ("broth", 200), ("salad_oil", 5)]),
    ("Ramen", "蔬食拉麵", [("noodles", 90), ("tofu", 100), ("shiitake", 40), ("corn", 50), ("bok_choy", 50), ("broth", 200), ("salad_oil", 5)]),
    # ---- SouthEastAsian ---------------------------------------------------
    ("SouthEastAsian", "泰式打拋豬肉飯", [("rice_white", 200), ("pork_mince", 110), ("tomato", 40), ("chili_sauce", 10), ("salad_oil", 8)]),
    ("SouthEastAsian", "泰式雞肉河粉", [("rice_noodle", 70), ("chicken_breast", 90), ("bean_sprout", 60), ("tomato", 40), ("chili_sauce", 8), ("salad_oil", 6)]),
    ("SouthEastAsian", "越南河粉", [("rice_noodle", 70), ("beef_hotpot", 80), ("bean_sprout", 60), ("kelp", 20), ("onion", 30), ("broth", 200), ("soy_sauce", 8)]),
    ("SouthEastAsian", "印尼炒飯", [("rice_white", 220), ("egg", 40), ("shrimp", 60), ("sweet_potato", 40), ("soy_sauce", 8), ("salad_oil", 10)]),
    # ---- Dessert ----------------------------------------------------------
    ("Dessert", "芒果冰", [("mango", 150), ("sugar", 30)]),
    ("Dessert", "紅豆冰", [("red_bean", 80), ("sugar", 25)]),
    ("Dessert", "豆花", [("soy_milk", 250), ("sugar", 12)]),
    ("Dessert", "珍珠奶茶(以無糖綠茶與糖漿近似)", [("green_tea", 300), ("sugar", 35)]),
    # ---- Steak ------------------------------------------------------------
    ("Steak", "菲力牛排", [("beef_steak", 200), ("potato", 120), ("tomato", 50), ("salad_oil", 12)]),
    ("Steak", "沙朗牛排", [("beef_sirloin", 220), ("potato", 120), ("cabbage", 60), ("salad_oil", 12)]),
    ("Steak", "牛排飯", [("beef_steak", 100), ("rice_white", 200), ("tomato", 40), ("salad_oil", 10)]),
    ("Steak", "黑椒牛排", [("beef_steak", 180), ("potato", 100), ("cabbage", 50), ("soy_sauce", 10), ("salad_oil", 10)]),
    # ---- Italian ----------------------------------------------------------
    ("Italian", "番茄義大利麵", [("spaghetti", 90), ("pasta_sauce", 80), ("salad_oil", 5)]),
    ("Italian", "肉醬義大利麵", [("spaghetti", 90), ("pork_mince", 90), ("tomato", 100), ("onion", 40), ("salad_oil", 10)]),
    ("Italian", "義大利燉飯(米以白飯熱量近似)", [("rice_white", 180), ("chicken_breast", 60), ("mushroom", 50), ("salad_oil", 10)]),
    ("Italian", "瑪格麗特披薩(以夏威夷披薩近似)", [("pizza", 200), ("tomato", 60), ("olive_oil", 5)]),
    # ---- Light ------------------------------------------------------------
    ("Light", "雞胸肉沙拉", [("chicken_breast", 120), ("cabbage", 80), ("tomato", 60), ("avocado", 40), ("olive_oil", 10)]),
    ("Light", "酪梨鮮蝦沙拉", [("shrimp", 100), ("avocado", 60), ("tomato", 60), ("corn", 40), ("olive_oil", 8)]),
    ("Light", "烤雞胸沙拉碗", [("chicken_breast", 120), ("sweet_potato", 100), ("spinach", 60), ("avocado", 30), ("olive_oil", 8)]),
    # ---- Cafe -------------------------------------------------------------
    ("Cafe", "拿鐵", [("milk", 150), ("black_coffee", 30)]),
    ("Cafe", "卡布奇諾", [("milk", 120), ("black_coffee", 60)]),
    ("Cafe", "火腿起司三明治", [("toast", 70), ("egg", 30), ("cheese", 30), ("cabbage", 40), ("salad_oil", 5)]),
    # ---- HotPot -----------------------------------------------------------
    ("HotPot", "涮涮鍋(豬肉)", [("pork_belly", 120), ("cabbage", 100), ("mushroom", 60), ("broth", 250), ("soy_sauce", 15), ("salad_oil", 5)]),
    ("HotPot", "涮涮鍋(牛肉)", [("beef_hotpot", 120), ("cabbage", 100), ("kelp", 50), ("broth", 250), ("soy_sauce", 15)]),
    ("HotPot", "素食鍋", [("tofu", 120), ("shiitake", 60), ("wood_ear", 40), ("cabbage", 100), ("broth", 250), ("salad_oil", 8)]),
    ("HotPot", "麻辣鍋", [("pork_belly", 100), ("shrimp", 80), ("bean_sprout", 60), ("chili_sauce", 20), ("broth", 200), ("salad_oil", 10)]),
    # ---- FastFood ---------------------------------------------------------
    ("FastFood", "炸雞排", [("chicken_cutlet", 150), ("salad_oil", 5)]),
    ("FastFood", "漢堡", [("beef_hotpot", 100), ("toast", 70), ("cabbage", 40), ("ketchup", 15), ("salad_oil", 8)]),
    ("FastFood", "薯條", [("potato", 150), ("salad_oil", 12)]),
    # ---- HongKong ---------------------------------------------------------
    ("HongKong", "港式叉燒飯", [("rice_white", 200), ("pork_chop", 120), ("bok_choy", 50), ("soy_sauce", 12), ("salad_oil", 5)]),
    ("HongKong", "燒臘雙拼飯", [("rice_white", 200), ("pork_chop", 100), ("chicken_leg", 100), ("soy_sauce", 12), ("salad_oil", 5)]),
    ("HongKong", "雲吞麵", [("noodles", 90), ("pork_mince", 50), ("shrimp", 50), ("bok_choy", 50), ("broth", 200), ("salad_oil", 5)]),
    ("HongKong", "港式奶茶(以茶湯與牛奶近似)", [("green_tea", 200), ("milk", 80), ("sugar", 30)]),
    # ---- Buffet -----------------------------------------------------------
    ("Buffet", "自助餐(肉類主食)", [("rice_white", 200), ("pork_chop", 100), ("chicken_breast", 80), ("cabbage", 80), ("salad_oil", 10)]),
    ("Buffet", "自助餐(海鮮)", [("rice_white", 200), ("shrimp", 100), ("sea_bass", 100), ("clam", 80), ("broth", 200), ("salad_oil", 8)]),
    ("Buffet", "自助沙拉吧", [("tomato", 100), ("cabbage", 100), ("corn", 50), ("sweet_potato", 60), ("avocado", 40), ("olive_oil", 12)]),
    # ---- American ---------------------------------------------------------
    ("American", "美式漢堡", [("beef_hotpot", 120), ("toast", 80), ("cheese", 30), ("ketchup", 20), ("salad_oil", 10)]),
    ("American", "美式炸雞", [("chicken_cutlet", 180), ("salad_oil", 10)]),
    ("American", "美式薯條", [("potato", 150), ("salad_oil", 12)]),
    # ---- Korean -----------------------------------------------------------
    ("Korean", "韓式泡菜鍋", [("pork_belly", 100), ("tofu", 120), ("bean_sprout", 60), ("chili_sauce", 20), ("broth", 250), ("salad_oil", 8)]),
    ("Korean", "韓式拌飯", [("rice_white", 200), ("beef_hotpot", 80), ("carrot", 40), ("spinach", 50), ("egg", 50), ("chili_sauce", 12), ("salad_oil", 8)]),
    ("Korean", "韓式炸雞", [("chicken_cutlet", 150), ("ketchup", 15), ("salad_oil", 12)]),
    ("Korean", "辣炒年糕(以米製品近似)", [("rice_cake", 150), ("cabbage", 80), ("chili_sauce", 15), ("ketchup", 10), ("salad_oil", 10)]),
    # ---- BreakfastBrunch --------------------------------------------------
    ("BreakfastBrunch", "班尼迪克蛋", [("toast", 60), ("egg", 100), ("spinach", 40), ("cheese", 20), ("ketchup", 10), ("salad_oil", 8)]),
    ("BreakfastBrunch", "法式吐司", [("toast", 70), ("egg", 60), ("milk", 80), ("honey", 10), ("salad_oil", 10)]),
    ("BreakfastBrunch", "舒芙蕾鬆餅", [("flour", 70), ("egg", 80), ("milk", 100), ("honey", 15), ("salad_oil", 10)]),
    # ---- Vegetarian -------------------------------------------------------
    ("Vegetarian", "素食便當", [("rice_white", 200), ("tofu", 90), ("shiitake", 50), ("spinach", 60), ("soy_sauce", 8), ("salad_oil", 8)]),
    ("Vegetarian", "素炒麵", [("noodles", 90), ("bean_sprout", 60), ("carrot", 40), ("cabbage", 60), ("soy_sauce", 10), ("salad_oil", 10)]),
    ("Vegetarian", "素食火鍋", [("tofu", 120), ("shiitake", 60), ("wood_ear", 40), ("cabbage", 100), ("broth", 250), ("salad_oil", 8)]),
    ("Vegetarian", "涼拌素菜", [("cabbage", 120), ("carrot", 40), ("sweet_potato", 60), ("sesame_paste", 15), ("soy_sauce", 8)]),
    # ---- French -----------------------------------------------------------
    ("French", "紅酒燉牛肉", [("beef_shank", 150), ("onion", 60), ("carrot", 60), ("tomato", 80), ("broth", 100), ("salad_oil", 10)]),
    ("French", "法式可頌", [("flour", 80), ("salad_oil", 15), ("milk", 60), ("sugar", 8), ("egg", 40)]),
    ("French", "洋蔥湯", [("onion", 120), ("broth", 200), ("salad_oil", 13)]),
    # ---- LouMei -----------------------------------------------------------
    ("LouMei", "滷肉飯", [("rice_white", 200), ("pork_mince", 90), ("braising_sauce", 15), ("bok_choy", 50)]),
    ("LouMei", "滷雞腿", [("chicken_leg", 150), ("braising_sauce", 15)]),
    ("LouMei", "滷豆干拼盤", [("dried_tofu", 100), ("wood_ear", 40), ("kelp", 40), ("braising_sauce", 15)]),
    ("LouMei", "滷白菜", [("cabbage", 150), ("braising_sauce", 12)]),
    # ---- Bar --------------------------------------------------------------
    ("Bar", "炸物拼盤", [("shrimp", 80), ("sweet_potato", 80), ("ketchup", 15), ("salad_oil", 15)]),
    ("Bar", "鹽酥雞", [("chicken_cutlet", 150), ("salad_oil", 12)]),
    ("Bar", "麻辣花生", [("peanut", 60), ("chili_sauce", 8), ("salad_oil", 6)]),
    # ---- Breakfast --------------------------------------------------------
    ("Breakfast", "火腿蛋吐司", [("toast", 60), ("egg", 50), ("salad_oil", 5)]),
    ("Breakfast", "蛋餅", [("flour", 50), ("egg", 60), ("ketchup", 10), ("salad_oil", 8)]),
    ("Breakfast", "蘿蔔糕", [("radish_cake", 120), ("egg", 40), ("salad_oil", 8)]),
    ("Breakfast", "豆漿配饅頭", [("soy_milk", 300), ("flour", 80), ("salad_oil", 3)]),
    # ---- Indian -----------------------------------------------------------
    ("Indian", "印度咖哩雞", [("chicken_breast", 120), ("potato", 80), ("onion", 60), ("tomato", 80), ("curry_roux", 40), ("salad_oil", 8)]),
    ("Indian", "坦都里烤雞", [("chicken_leg", 160), ("yogurt", 80), ("onion", 40), ("salad_oil", 8)]),
    ("Indian", "印度拉茶", [("milk", 80), ("green_tea", 150), ("sugar", 25)]),
    # ---- Exotic -----------------------------------------------------------
    ("Exotic", "墨西哥雞肉捲餅", [("chicken_breast", 100), ("flour", 60), ("tomato", 50), ("cabbage", 50), ("cheese", 30), ("ketchup", 20), ("salad_oil", 5)]),
    ("Exotic", "墨西哥烤肉飯", [("rice_white", 200), ("pork_chop", 100), ("corn", 60), ("tomato", 50), ("salad_oil", 8)]),
    ("Exotic", "泰式冬陰功海鮮湯", [("shrimp", 100), ("clam", 60), ("tomato", 80), ("mushroom", 40), ("chili_sauce", 15), ("broth", 250), ("salad_oil", 6)]),
]

PROVENANCE_PHRASE = "依店家名稱與型別推論之代表性餐點，非店家實際菜單"


# --------------------------------------------------------------------------- #
# raw readers
# --------------------------------------------------------------------------- #
def read_manifest(raw_dir: Path) -> dict:
    path = raw_dir / "sources_manifest.json"
    if not path.exists():
        raise SystemExit(
            f"ERROR: {path} not found.\n"
            "       Run `python scripts/fetch_sources.py` first (it writes the manifest)."
        )
    return json.loads(path.read_text(encoding="utf-8"))


def manifest_fetched_at(manifest: dict, name: str) -> str:
    for entry in manifest.get("sources", []):
        if entry.get("name") == name:
            return entry.get("fetched_at", "")
    return ""


def manifest_url(manifest: dict, name: str) -> str:
    for entry in manifest.get("sources", []):
        if entry.get("name") == name:
            return entry.get("url", "")
    return ""


def find_ntufood_csv(raw_dir: Path) -> Path:
    candidates = [
        raw_dir / "ntufood" / "ntufood" / "generate" / "data.csv",
        raw_dir / "ntufood" / "generate" / "data.csv",
    ]
    for path in candidates:
        if path.exists():
            return path
    matches = sorted(raw_dir.glob("ntufood/**/generate/data.csv"))
    if matches:
        return matches[0]
    raise SystemExit(
        "ERROR: NTUFOOD generate/data.csv not found under data/raw/.\n"
        "       Run `python scripts/fetch_sources.py` first."
    )


def find_fda_zip(raw_dir: Path) -> Path:
    matches = sorted((raw_dir / "fda").glob("*.zip"))
    if not matches:
        raise SystemExit(
            "ERROR: FDA dataset zip not found under data/raw/fda/.\n"
            "       Run `python scripts/fetch_sources.py` first."
        )
    return matches[0]


def read_restaurants(csv_path: Path) -> list[dict]:
    with csv_path.open("r", encoding="utf-8-sig", newline="") as handle:
        rows = list(csv.DictReader(handle))
    restaurants = []
    for index, row in enumerate(rows, start=1):
        lat, _, lng = (row.get("Coordinates") or "").partition(",")
        price = (row.get("Price") or "").strip()
        restaurant = {
            "restaurant_id": f"R{index:03d}",
            "name_zh": (row.get("Restaurant") or "").strip(),
            "area": LOCATION_ZH.get((row.get("Location") or "").strip(), (row.get("Location") or "").strip()),
            "area_code": (row.get("Location") or "").strip(),
            "genre": (row.get("Genre") or "").strip(),
            "genre_zh": GENRE_ZH.get((row.get("Genre") or "").strip(), (row.get("Genre") or "").strip()),
            "price_tier": price,
            "lat": lat.strip(),
            "lng": lng.strip(),
        }
        for source_col, target_col in TAG_COLUMNS:
            restaurant[target_col] = "1" if (row.get(source_col) or "").strip() == "O" else "0"
        restaurants.append(restaurant)
    return restaurants


# --------------------------------------------------------------------------- #
# FDA streaming scan
# --------------------------------------------------------------------------- #
ANALYSIS_ITEMS = {
    "熱量": "kcal",
    "總碳水化合物": "carbs",
    "粗蛋白": "protein",
    "粗脂肪": "fat",
    "膳食纖維": "fiber",
    "鈉": "sodium",
}


def scan_fda(zip_path: Path, wanted: Iterable[str]) -> dict[str, dict]:
    """Stream the CSV inside the zip and keep only the requested samples.

    The archive member is read line by line through ``zipfile`` - the 66 MB CSV
    is never written to disk and never held in memory as a whole.
    """
    wanted = set(wanted)
    found: dict[str, dict] = {name: {} for name in wanted}
    with zipfile.ZipFile(zip_path) as archive:
        members = [info for info in archive.infolist() if not info.is_dir()]
        if not members:
            raise SystemExit(f"ERROR: {zip_path} contains no files")
        member = max(members, key=lambda info: info.file_size)
        with archive.open(member) as raw:
            stream = TextIOWrapper(raw, encoding="utf-8-sig", newline="")
            reader = csv.reader(stream)
            try:
                header = next(reader)
            except StopIteration:
                raise SystemExit(f"ERROR: {member.filename} is empty")
            index = {name: position for position, name in enumerate(header)}
            missing = [
                column
                for column in ("樣品名稱", "分析項", "每100克含量", "含量單位", "食品分類", "資料類別")
                if column not in index
            ]
            if missing:
                raise SystemExit(f"ERROR: unexpected FDA CSV layout, missing columns: {missing}")
            i_name = index["樣品名稱"]
            i_item = index["分析項"]
            i_value = index["每100克含量"]
            i_food = index["食品分類"]
            i_kind = index["資料類別"]
            for row in reader:
                if len(row) <= i_value:
                    continue
                sample = row[i_name].strip()
                if sample not in wanted:
                    continue
                field = ANALYSIS_ITEMS.get(row[i_item].strip())
                if field is None:
                    continue
                raw_value = row[i_value].strip()
                if not raw_value:
                    continue
                try:
                    value = float(raw_value)
                except ValueError:
                    continue
                bucket = found[sample]
                # 樣品基本資料 wins over 樣品平均值 when both exist
                if field in bucket and row[i_kind].strip() != "樣品基本資料":
                    continue
                bucket[field] = value
                bucket.setdefault("food_category", row[i_food].strip())
    return found


# --------------------------------------------------------------------------- #
# builders
# --------------------------------------------------------------------------- #
def build_nutrition_reference(fda_values: dict, source_url: str, fetched_at: str) -> list[dict]:
    rows = []
    for key, name_zh, sample_name, role in INGREDIENTS:
        values = fda_values.get(sample_name)
        if values is None:
            raise SystemExit(f"ERROR: FDA sample not found in dataset: {sample_name!r} (ingredient {key})")
        if "kcal" not in values:
            raise SystemExit(f"ERROR: FDA sample has no 熱量 row: {sample_name!r}")
        rows.append(
            {
                "ingredient_key": key,
                "name_zh": name_zh,
                "category": values.get("food_category", ""),
                "per100g_kcal": round(float(values.get("kcal", 0.0)), 1),
                "per100g_carbs_g": round(float(values.get("carbs", 0.0) or 0.0), 1),
                "per100g_protein_g": round(float(values.get("protein", 0.0) or 0.0), 1),
                "per100g_fat_g": round(float(values.get("fat", 0.0) or 0.0), 1),
                "per100g_fiber_g": round(float(values.get("fiber", 0.0) or 0.0), 1),
                "per100g_sodium_mg": round(float(values.get("sodium", 0.0) or 0.0), 1),
                "fda_sample_name": sample_name,
                "source": "FDA 食品營養成分資料集",
                "source_url": source_url,
                "fetched_at": fetched_at,
            }
        )
    return rows


def median_price_tier(restaurants: list[dict]) -> str:
    tiers = [int(r["price_tier"]) for r in restaurants if r["price_tier"].isdigit()]
    if not tiers:
        return ""
    return str(int(statistics.median(tiers)))


def build_meals(restaurants: list[dict], nutrition_by_key: dict) -> list[dict]:
    by_genre_area: dict[tuple[str, str], list[dict]] = {}
    by_genre: dict[str, list[dict]] = {}
    for restaurant in restaurants:
        by_genre_area.setdefault((restaurant["area_code"], restaurant["genre"]), []).append(restaurant)
        by_genre.setdefault(restaurant["genre"], []).append(restaurant)
    global_median = median_price_tier(restaurants)

    # The first meal of every genre is attached to the first NTUFOOD restaurant
    # of that genre (sorted by restaurant_id).  Every other meal stays generic
    # for the genre - linking a made-up dish to an arbitrary restaurant would
    # over-claim what that restaurant actually serves.
    genre_slots: dict[str, list[dict]] = {}
    for genre, group in by_genre.items():
        genre_slots[genre] = sorted(group, key=lambda r: r["restaurant_id"])
    linked_genres: set[str] = set()

    rows = []
    for index, (genre, meal_name, items) in enumerate(MEAL_RECIPES, start=1):
        meal_id = f"M{index:03d}"
        restaurant = None
        candidates = genre_slots.get(genre, [])
        if candidates and genre not in linked_genres:
            restaurant = candidates[0]
            linked_genres.add(genre)

        grams_by_role = {"staple": 0.0, "protein": 0.0, "veg": 0.0, "sauce": 0.0}
        totals = {"kcal": 0.0, "carbs": 0.0, "protein": 0.0, "fat": 0.0, "fiber": 0.0, "sodium": 0.0}
        keys = []
        for key, grams in items:
            nutrition = nutrition_by_key.get(key)
            if nutrition is None:
                raise SystemExit(f"ERROR: meal {meal_id} uses unknown ingredient {key!r}")
            role = INGREDIENT_ROLE[key]
            grams_by_role[role] += grams
            keys.append(key)
            factor = grams / 100.0
            totals["kcal"] += factor * nutrition["per100g_kcal"]
            totals["carbs"] += factor * nutrition["per100g_carbs_g"]
            totals["protein"] += factor * nutrition["per100g_protein_g"]
            totals["fat"] += factor * nutrition["per100g_fat_g"]
            totals["fiber"] += factor * nutrition["per100g_fiber_g"]
            totals["sodium"] += factor * nutrition["per100g_sodium_mg"]

        if restaurant is not None:
            price_tier = median_price_tier(by_genre_area.get((restaurant["area_code"], genre), []))
            if not price_tier:
                price_tier = median_price_tier(by_genre.get(genre, []))
            if not price_tier:
                price_tier = global_median
            price_note = f"price_tier 為同區域({restaurant['area']})同型別 NTUFOOD 價位中位數"
            restaurant_id = restaurant["restaurant_id"]
            restaurant_name = restaurant["name_zh"]
        else:
            price_tier = median_price_tier(by_genre.get(genre, [])) or global_median
            price_note = "price_tier 為同型別 NTUFOOD 價位中位數(該型別通用餐點,推定)"
            restaurant_id = ""
            restaurant_name = ""

        dry_note = "份量含乾重成分(米/麵/粉)時以乾重計" if any(k in DRY_STATE_INGREDIENTS for k in keys) else ""
        note_parts = [PROVENANCE_PHRASE, "份量與營養為推估值", price_note]
        if dry_note:
            note_parts.append(dry_note)
        if "broth" in keys:
            note_parts.append("高湯以未稀釋濃高湯計,鈉為上限估計")
        note_parts.append("未含店家實際菜單、實際份量與照片")

        rows.append(
            {
                "meal_id": meal_id,
                "restaurant_id": restaurant_id,
                "restaurant_name_zh": restaurant_name,
                "genre": genre,
                "genre_zh": GENRE_ZH.get(genre, genre),
                "meal_name_zh": meal_name,
                "staple_g": round(grams_by_role["staple"], 1),
                "protein_g": round(grams_by_role["protein"], 1),
                "veg_g": round(grams_by_role["veg"], 1),
                "sauce_g": round(grams_by_role["sauce"], 1),
                "ingredient_keys": "|".join(keys),
                "est_kcal": round(totals["kcal"], 1),
                "est_carbs_g": round(totals["carbs"], 1),
                "est_protein_g": round(totals["protein"], 1),
                "est_fat_g": round(totals["fat"], 1),
                "est_fiber_g": round(totals["fiber"], 1),
                "est_sodium_mg": round(totals["sodium"], 1),
                "price_tier": price_tier,
                "confidence": "Estimated",
                "nutrition_basis": "fda_per100g_scaling",
                "provenance_note": ";".join(note_parts),
                "source": "NTUFOOD_genre_inference+FDA_per100g",
            }
        )
    return rows


INGREDIENT_ROLE = {key: role for key, _name, _sample, role in INGREDIENTS}


# --------------------------------------------------------------------------- #
# writers
# --------------------------------------------------------------------------- #
def write_csv(path: Path, header: list[str], rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=header, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


RESTAURANT_HEADER = [
    "restaurant_id",
    "name_zh",
    "area",
    "genre",
    "genre_zh",
    "price_tier",
    "one_person",
    "dating",
    "gathering",
    "fast_serve",
    "slow_eat",
    "lat",
    "lng",
    "source",
    "source_url",
    "source_fetched_at",
]

NUTRITION_HEADER = [
    "ingredient_key",
    "name_zh",
    "category",
    "per100g_kcal",
    "per100g_carbs_g",
    "per100g_protein_g",
    "per100g_fat_g",
    "per100g_fiber_g",
    "per100g_sodium_mg",
    "fda_sample_name",
    "source",
    "source_url",
    "fetched_at",
]

MEAL_HEADER = [
    "meal_id",
    "restaurant_id",
    "restaurant_name_zh",
    "genre",
    "genre_zh",
    "meal_name_zh",
    "staple_g",
    "protein_g",
    "veg_g",
    "sauce_g",
    "ingredient_keys",
    "est_kcal",
    "est_carbs_g",
    "est_protein_g",
    "est_fat_g",
    "est_fiber_g",
    "est_sodium_mg",
    "price_tier",
    "confidence",
    "nutrition_basis",
    "provenance_note",
    "source",
]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build the processed CSV files.")
    parser.add_argument("--data-dir", default=str(DEFAULT_DATA_DIR))
    args = parser.parse_args(argv)

    data_dir = Path(args.data_dir).resolve()
    raw_dir = data_dir / "raw"
    out_dir = data_dir / "processed"

    manifest = read_manifest(raw_dir)
    ntufood_fetched = manifest_fetched_at(manifest, "ntufood")
    fda_fetched = manifest_fetched_at(manifest, "fda_nutrition")
    ntufood_url = manifest_url(manifest, "ntufood")
    fda_url = manifest_url(manifest, "fda_nutrition")

    # ---- restaurants -----------------------------------------------------
    restaurants = read_restaurants(find_ntufood_csv(raw_dir))
    restaurant_rows = []
    for restaurant in restaurants:
        restaurant_rows.append(
            {
                "restaurant_id": restaurant["restaurant_id"],
                "name_zh": restaurant["name_zh"],
                "area": restaurant["area"],
                "genre": restaurant["genre"],
                "genre_zh": restaurant["genre_zh"],
                "price_tier": restaurant["price_tier"],
                "one_person": restaurant["one_person"],
                "dating": restaurant["dating"],
                "gathering": restaurant["gathering"],
                "fast_serve": restaurant["fast_serve"],
                "slow_eat": restaurant["slow_eat"],
                "lat": restaurant["lat"],
                "lng": restaurant["lng"],
                "source": "NTUFOOD",
                "source_url": ntufood_url,
                "source_fetched_at": ntufood_fetched,
            }
        )
    write_csv(out_dir / "restaurants.csv", RESTAURANT_HEADER, restaurant_rows)

    genre_rows = [
        {"genre": genre, "genre_zh": genre_zh}
        for genre, genre_zh in sorted(GENRE_ZH.items(), key=lambda item: item[1])
    ]
    write_csv(out_dir / "genre_map.csv", ["genre", "genre_zh"], genre_rows)

    # ---- nutrition reference ---------------------------------------------
    wanted_samples = {sample for _key, _name, sample, _role in INGREDIENTS}
    fda_values = scan_fda(find_fda_zip(raw_dir), wanted_samples)
    nutrition_rows = build_nutrition_reference(fda_values, fda_url, fda_fetched)
    write_csv(out_dir / "nutrition_reference.csv", NUTRITION_HEADER, nutrition_rows)

    # ---- meals -----------------------------------------------------------
    nutrition_by_key = {row["ingredient_key"]: row for row in nutrition_rows}
    meal_rows = build_meals(restaurants, nutrition_by_key)
    write_csv(out_dir / "meals.csv", MEAL_HEADER, meal_rows)

    # ---- report ----------------------------------------------------------
    linked = sum(1 for row in meal_rows if row["restaurant_id"])
    genres = len({row["genre"] for row in meal_rows})
    print("==> data/processed written")
    print(f"  restaurants.csv        : {len(restaurant_rows)} rows")
    print(f"  genre_map.csv          : {len(genre_rows)} rows")
    print(f"  nutrition_reference.csv: {len(nutrition_rows)} rows")
    print(
        f"  meals.csv              : {len(meal_rows)} rows "
        f"({genres} genres, {linked} linked to a real NTUFOOD restaurant)"
    )
    total_kcal = sum(row["est_kcal"] for row in meal_rows)
    print(f"  meals mean est_kcal    : {total_kcal / len(meal_rows):.1f} kcal")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
