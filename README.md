# Bleez Fit: a weight-gain tracker app with a C++ engine

**Course:** Computer Programming (4-CPR-10-386), School of Engineering, Fall 2026-2027. Final project.
**Author:** Nasibillo Mirkomilov, Student ID: 260183, Individual project

Bleez Fit is a **Flutter mobile app** for students who want to **gain or keep weight in a healthy way**. It tracks what you eat and drink, how you sleep and which supplements you take, and it suggests meals you can cook with the food already in your kitchen.

The app's "brain" is a **C++17 engine** in [`native/`](native/). It works out calories and macros, reads meals typed as text, ranks recipes and builds cooking guides. The Flutter app calls it directly through `dart:ffi`. The same engine also builds as a **console program** (`bleez_cli`), so the C++ part can be tested and demonstrated on its own.

<p align="center">
  <img src="screenshots/01-home.png" width="230" alt="Home screen with daily calories">
  <img src="screenshots/06-cook.png" width="230" alt="Food suggestions screen">
  <img src="screenshots/02-sleep.png" width="230" alt="Sleep screen with the quality grid">
</p>

---

## Contents

- [Features](#features)
- [How the app works](#how-the-app-works)
- [Tech stack](#tech-stack)
- [Project structure](#project-structure)
- [How to run the app](#how-to-run-the-app)
- [How to compile and run the C++ console program](#how-to-compile-and-run-the-c-console-program)
- [Sample inputs and outputs](#sample-inputs-and-outputs)
- [How invalid input is handled](#how-invalid-input-is-handled)
- [Main algorithms](#main-algorithms)
- [C++ concepts used](#c-concepts-used)
- [Screenshots](#screenshots)
- [Acknowledgements](#acknowledgements)
- [Future improvements](#future-improvements)

---

## Features

| Part of the app | What you can do |
|---|---|
| **Welcome / onboarding** | Enter sex, age, height, weight and goal. Allow the camera and notifications. A short tour then shows the main parts of the app. |
| **Home** | See one ring with calories left today, plus progress bars for protein, carbs, fat and water |
| **Log food** (the **+** button) | Pick a quick meal, type a meal in words (for example `2 eggs, 150g rice and a banana`), enter numbers by hand, or take or choose a photo |
| **Add water** (the **+** button) | Add a glass in one tap or type a custom amount in ml |
| **Cook** | Save what's in your fridge and which cooking tools you own, then get recipe ideas that fit your next meal. Filter them, or show only recipes you can make right now. |
| **Cook mode** | A checklist of ingredients scaled to your number of servings, then step-by-step instructions with timers. Log the meal when you finish. |
| **Sleep** | Start "Sleep now" at bedtime or add a night by hand. See a 5-week quality grid, average sleep and bedtime, a streak, tips and the last 10 nights. |
| **Supplements** | Add supplements to take every day, on weekdays or on weekends, and tick them off each day |
| **Settings** | Edit your name and the calorie calculator inputs. Manage supplements. |

Everything is stored **on the phone** in a SQLite database. Nothing is uploaded unless you choose to use the AI (see below).

---

## How the app works

```
Flutter screens (lib/screens)
        │
        ▼
Services (lib/services) ──► SQLite database on the phone (sqflite)
        │
        ├──► C++ engine through dart:ffi (lib/native/bleez_native.dart → native/bleez_ffi.h)
        │        calorie coach · meal text calculator · pantry matching · recipe ranking · cook guide
        │
        └──► AI (optional, only after the user agrees)
                 used only when the C++ engine is not sure about an answer
```

**The C++ engine always goes first.** For example, when you type a meal:

1. The app sends the text to `analyzeMeal()` in C++. The engine returns calories, macros, a status and a confidence score (0-100).
2. If the engine recognised everything and the confidence is 70 or more, the result is used straight away.
3. If not, the app asks **"Use AI to calculate this?"** Only if you agree is the text (or photo) sent to an AI model.

The calorie coach works the same way, with two extra rules:
- The engine's `checkTargets()` checks the AI's answer for safety.
- Details of users under 18 are never sent to the AI.

The AI requests go through a small proxy server to Groq's API. Text uses the `openai/gpt-oss-120b` model, and photos use `qwen/qwen3.8-27b`.

---

## Tech stack

| Area | Tools |
|---|---|
| App | Flutter 3 (Dart 3.8+), Material 3 |
| Engine | C++17, built with CMake (Android) and CocoaPods (iOS) |
| Dart ↔ C++ | `dart:ffi` and the `ffi` package |
| Storage | `sqflite` (SQLite), `shared_preferences`, `flutter_secure_storage` |
| Charts and UI | `fl_chart`, `google_fonts`, `lottie`, `google_nav_bar` |
| Camera and photos | `camera`, `image_picker`, `permission_handler` |
| Network (AI only) | `http` |
| IDE | Android Studio and Xcode |

The full list of packages is in [`pubspec.yaml`](pubspec.yaml).

---

## Project structure

```
bleez_fit/
├── lib/                         # Flutter app (Dart)
│   ├── main.dart                # app start: theme, first screen
│   ├── root_nav.dart            # bottom tabs, + button menu, app tour
│   ├── screens/
│   │   ├── welcome_screen.dart      # onboarding
│   │   ├── home_screen.dart         # daily calories and macros
│   │   ├── log_food_screen.dart     # log a meal (text, photo, manual)
│   │   ├── water_screen.dart        # add water
│   │   ├── food_suggest.dart        # Cook tab: meal ideas
│   │   ├── fridge_setup.dart        # pantry and cooking tools
│   │   ├── cook_mode_page.dart      # step-by-step cooking
│   │   ├── sleep_screen.dart        # sleep log, grid, stats, history
│   │   ├── supplements_screen.dart  # supplements checklist
│   │   └── settings_screen.dart     # profile and calorie calculator
│   ├── services/
│   │   ├── db_service.dart              # SQLite tables and queries
│   │   ├── prefs_service.dart           # saved settings
│   │   ├── calorie_service.dart         # C++ calorie coach, then AI if needed
│   │   ├── pantry_service.dart          # C++ pantry matching
│   │   ├── food_suggestion_engine.dart  # C++ recipe ranking
│   │   └── gemini_service.dart          # AI requests (optional). File name kept from an earlier version; it calls Groq.
│   ├── native/bleez_native.dart # dart:ffi bridge to the C++ engine
│   ├── models/, widgets/, theme/
├── native/                      # C++17 engine
│   ├── bleez_ffi.h/.cpp         # plain C functions (bf_*) that the app calls
│   ├── main.cpp                 # console program (menu) for testing and the demo
│   ├── food_data.h/.cpp         # structs, enums, bit flags; 72 foods and 118 recipes
│   ├── text_utils.h/.cpp        # cleanText, editDistance (2D array), splitBy
│   ├── kitchen.h/.cpp           # tool and diet flags, profile file
│   ├── pantry.h/.cpp            # pantry text → grams of each food
│   ├── recipe_engine.h/.cpp     # filter, score, rank recipes
│   ├── cook.h/.cpp              # scaled ingredients and step timers
│   ├── calorie.h/.cpp           # calorie coach
│   ├── meal.h/.cpp, meal_data.cpp   # meal text → calories and macros
│   ├── CMakeLists.txt           # Android library + console program
│   └── bleez_native.podspec     # iOS build
├── images/, lotties/            # app images and animations
├── screenshots/                 # screenshots for this README and the report
├── android/, ios/, macos/, web/, windows/, linux/   # platform folders
├── test/                        # Flutter tests
└── pubspec.yaml                 # app name, packages and assets
```

---

## How to run the app

### What you need

- The [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.x, with Dart 3.8 or newer)
- **For iOS:** a Mac with Xcode and CocoaPods
- **For Android:** Android Studio with the Android SDK, **NDK** and **CMake** (install them in SDK Manager → SDK Tools)

Check your setup with:

```bash
flutter doctor
```

### Steps

1. Clone the repository and open its folder:

   ```bash
   git clone https://github.com/billocodes/bleez_fit.git
   ```

   ```bash
   cd bleez_fit
   ```

2. Download the packages:

   ```bash
   flutter pub get
   ```

3. Start an iPhone simulator or an Android emulator, or connect a phone.

4. Run the app:

   ```bash
   flutter run
   ```

The C++ engine is compiled automatically during the build:
- **Android:** Gradle builds it from `native/CMakeLists.txt`.
- **iOS:** CocoaPods builds it from `native/bleez_native.podspec`.

You don't need to compile it yourself.

On first launch the app shows the welcome screens. The AI features need an internet connection. Everything else works offline.

---

## How to compile and run the C++ console program

The console program uses the same C++ functions as the app. It's the quickest way to test the engine without a phone. You only need a C++17 compiler: g++ or clang++ on macOS or Linux, or MinGW / MSYS2 on Windows.

### Option 1: one g++ command (recommended)

```bash
cd native
```

```bash
g++ -std=c++17 -Wall -o bleez_cli main.cpp food_data.cpp text_utils.cpp kitchen.cpp pantry.cpp recipe_engine.cpp cook.cpp calorie.cpp meal.cpp meal_data.cpp bleez_ffi.cpp
```

```bash
./bleez_cli
```

On Windows, run `bleez_cli.exe` instead.

### Option 2: CMake

```bash
cmake -S native -B native/build
```

```bash
cmake --build native/build
```

```bash
./native/build/bleez_cli
```

On the first run the program asks for your cooking tools and saves them to `kitchen_profile.txt` in the current folder. To see the first-launch flow again, delete that file.

---

## Sample inputs and outputs

All output below is copied from a real run of `bleez_cli`. Long recipe steps are shortened with `…`. The app shows the same results on its screens.

### 1. First launch: kitchen setup

```
=== Bleez Fit: food suggestion engine ===
First launch!
Cooking tools (comma separated: stove, oven, microwave, blender, air fryer, grill, rice cooker): stove, microwave
Kitchen saved (flags = 5).
Avoid (meat, fish, dairy, gluten, nuts, egg, vegetarian, vegan; Enter = none):
```

`stove` is 1 and `microwave` is 4, so the saved flags are `1 | 4 = 5`.

### 2. Menu option 1: enter the pantry

Input:

```
chicken breast:500; rice:1000; tomato; onion; garlic; greek yogurt:500; chili; olive oil; eggs; brocoli
```

Output (match type | what you typed | food it matched | grams):

```
10 item(s) recognised.
EXACT|chicken breast|chicken breast|500
EXACT|rice|rice|1000
EXACT|tomatoes|tomatoes|150
...
FUZZY|brocoli|broccoli|150
```

- `tomato` is changed to `tomatoes` by the alias list before matching, so the output shows `EXACT` with the name `tomatoes`.
- `brocoli` (a typo) matched `broccoli` through edit distance.
- Items typed without grams get a default amount.

### 3. Menu option 2: suggest meals

Input: targets `600 40 60 15` (kcal, protein, carbs, fat) and buy at most `1` product.

```
id|name|kcal|P|C|F|coverage%|score|used|missing|cuisine|min|prep
69|Chicken Tikka-style Curry|429|43.7|37.6|10.4|100|81.6|chicken breast,tomatoes,greek yogurt,…||Indian-inspired|40|…
0|Chicken & Rice Bowl|622|56.0|70.4|11.5|75|81.4|chicken breast,rice,broccoli,olive oil|soy sauce|Home-style|20|…
16|Rice & Lentil Bowl|429|18.0|75.6|6.1|67|63.4|rice,onion,olive oil|lentils|Middle Eastern|30|…
71|Shakshuka|298|16.2|17.6|19.1|83|58.7|eggs,tomatoes,onion,garlic,chili,olive oil|bell pepper|Middle Eastern|25|…
```

Recipes that need an oven are never shown, because this kitchen has only a stove and a microwave. The first result is the same Chicken Tikka-style Curry card shown on the app's Cook tab.

### 4. Menu option 3: cook a meal

Input: recipe id `0`, servings `2`.

```
H|Chicken & Rice Bowl|2|20|Home-style|Stove
I|chicken breast|300
I|rice|450
I|broccoli|200
I|soy sauce|15
I|olive oil|10
S|Cook the rice following the pack instructions, about 15 minutes.|900
S|Slice the chicken into strips and season. Pan-sear in a little oil for 6 minutes, …|360
S|Add the broccoli to a pan with a splash of water, cover and steam for 4 minutes.|240
S|Toss the chicken with soy sauce. Serve over the rice with the broccoli.|0
```

- `H` is the header line.
- `I` lines are ingredients scaled to 2 servings.
- `S` lines are steps. The last number is the timer in seconds, found in the step text.

The app's cook mode is built from these lines.

### 5. Menu option 4: calorie coach

Input: `0 17 180 54 0` (male, 17 years, 180 cm, 54 kg, body fat unknown) and `3 3 2 60 120` (activity 3, 3 workouts a week, goal gain, target 60 kg in 120 days).

```
R|UNRELIABLE|30|mifflin-st-jeor|1585|2635|2930|97|438|88|2150|9.0|0.27|22.4|16.7|1.66
W|GOAL_TOO_FAST|That date needs 0.35 kg/week, which is not safe. Your plan is paced at 0.27 kg/week instead (about 22 weeks).
W|YOUNG_AGE|Under 18 the formulas are only rough; growth needs extra energy.
W|EXTREME_BMI|At a BMI of 16.7 the formulas are less reliable.
```

The result line gives:
- BMR 1585 and TDEE 2635
- a target of **2930 kcal**, with 97 g protein, 438 g carbs and 88 g fat
- 2150 ml of water and 9 h of sleep

The program slowed the goal to a safe pace and explained why in the `W` lines. In the app, this plan becomes your daily goals during onboarding, and the Home screen's calorie ring uses them. You can change the goals later in Settings.

---

## How invalid input is handled

| Input | What happens |
|---|---|
| A letter or out-of-range number in the console menu (`abc`, `9`) | `readChoice()` clears the error with `cin.clear()` and `cin.ignore()`, then asks again: `Please enter a number from 0 to 4:` |
| No known cooking tool (for example `banana-phone`) | Unknown names are ignored. If no tool is recognised, it shows `Hint: pick at least one tool.` and asks again. |
| A typo in a food name (`brocoli`) | Matched by edit distance and marked `FUZZY` |
| Negative or zero meal targets | `Four non-negative numbers (kcal > 0), please:` |
| Impossible body data (height 20 cm) | The calorie coach returns `INVALID` with `BAD_HEIGHT: Height must be between 120 and 230 cm.` |
| An unsafe goal (losing weight while underweight, or when under 18) | Returns `BLOCKED` with the reason and gives no numbers |
| A meal the engine can't fully read | Status `PARTIAL` or `UNKNOWN`. The app then offers the AI instead of guessing. |
| No internet or a busy AI service | The app shows a short message, such as "The AI service is busy right now. Please try again in a minute." |
| No recipe matches | `No matches. Add more products or allow buying more.` |
| End of input (Ctrl+D, or a closed input file) | The console program exits cleanly instead of looping forever |

---

## Main algorithms

### Meal suggestions (`recipe_engine.cpp`)

1. Go through every recipe in the `RECIPES` array.
2. **Tools filter:** `toolsNeeded & ~toolFlags` keeps only the tools the user doesn't have. If the result is not 0, skip the recipe.
3. **Diet filter:** skip the recipe if any ingredient contains a flag the user wants to avoid.
4. **Coverage:** the number of ingredients the user has, divided by the number the recipe needs. Staples like oil are not counted. Skip the recipe if more than `maxMissing` products would have to be bought.
5. **Nutrition per serving:** for each ingredient, `value per 100 g × grams / 100`, then divide by the number of servings.
6. **Fit score:** how close one serving is to the targets. Calories count 50%, protein 20%, carbs 15% and fat 15%.
7. **Final score:** `0.7 × fit + 0.3 × coverage × 100`.
8. Keep only the best N in a fixed array, then sort them with a **selection sort**.

### Pantry matching (`pantry.cpp`, `text_utils.cpp`)

1. Split the input on `;` and the name from the grams on `:`.
2. Clean the text: trim spaces and make it lowercase.
3. Try to match the food in this order: exact name, alias (`tomato` → `tomatoes`), then the closest name by **Levenshtein edit distance**. Edit distance is computed with a 2D array.

### Calorie coach (`calorie.cpp`)

1. Check the input ranges first.
2. Calculate BMR with the **Mifflin-St Jeor** formula. When body fat is known, use Katch-McArdle instead. If the two formulas differ by more than 15%, mix them and lower the confidence.
3. Multiply BMR by an activity factor to get TDEE.
4. Choose a safe weekly weight change, then work out calories, macros, water and sleep.
5. Give a confidence score and the status `OK`, `ADJUSTED`, `UNRELIABLE`, `BLOCKED` or `INVALID`.

---

## C++ concepts used

| Concept | Where |
|---|---|
| Functions and header files (modular code) | Every `.h`/`.cpp` pair in `native/` |
| Loops and decisions | `main.cpp` menu loop, `recipe_engine.cpp` |
| Arrays and 2D arrays | `FOODS[]`, `RECIPES[]`, `pantryGrams[]`, the edit distance table in `text_utils.cpp` |
| Structures | `Food`, `Recipe`, `Ingredient`, `Alias`, `MealFood` in `food_data.h` and `meal.h` |
| Enums | `FoodId` in `food_data.h` |
| Strings | `cleanText`, `splitBy`, parsing in `pantry.cpp` and `meal.cpp` |
| File input and output | `saveProfile` / `loadProfile` with `kitchen_profile.txt` |
| Bitwise operators | Tool and diet flags (`&`, `\|`, `~`) |
| Sorting and searching | Selection sort and top-N in `recipe_engine.cpp`, food name lookup |
| Input validation | `readChoice()`, `cin.fail()` / `cin.clear()` / `cin.ignore()` in `main.cpp` |
| Pointers and C strings | `const char*` in the `bf_*` functions in `bleez_ffi.h` |
| Interfacing with other languages | `extern "C"` functions called from Dart through FFI |

---

## Screenshots

Taken on the iPhone 18 Pro simulator. The sleep history is demo data.

| Home | Cook | Sleep |
|---|---|---|
| <img src="screenshots/01-home.png" width="220"> | <img src="screenshots/06-cook.png" width="220"> | <img src="screenshots/02-sleep.png" width="220"> |

| Sleep stats | Sleep history | Add a night |
|---|---|---|
| <img src="screenshots/03-sleep-stats.png" width="220"> | <img src="screenshots/04-sleep-history.png" width="220"> | <img src="screenshots/05-add-a-night.png" width="220"> |

| Settings | Snack Detective (new) |
|---|---|
| <img src="screenshots/07-settings.png" width="220"> | <img src="screenshots/08-snack-detective.png" width="220"> |

---

## Acknowledgements

- **BMR formulas:** Mifflin, M. D., St Jeor, S. T., et al. (1990), *A new predictive equation for resting energy expenditure in healthy individuals*, American Journal of Clinical Nutrition. Katch-McArdle is used when body fat is known.
- **Food nutrition values:** USDA FoodData Central (https://fdc.nal.usda.gov/), values per 100 g.
- **Edit distance:** the standard Levenshtein dynamic programming algorithm.
- **AI estimates in the app:** Groq API (`openai/gpt-oss-120b` for text, `qwen/qwen3.8-27b` for photos).
- **Flutter packages:** listed in [`pubspec.yaml`](pubspec.yaml).
- **AI tools used while writing the code:** I used AI agents when I could not connect flutter with c++ and for other minor errors.
- **Classmate feedback:** Iroda Xasanova (260323, C3) suggested four changes. Three are built: more recipes and fridge items (12 new foods, 10 new recipes; nutrition from USDA FoodData Central), a playful "Snack Detective" card that asks about extra food between meals (`lib/widgets/snack_check.dart`), and a fix for the glitch after the last step in messy-hands mode (`lib/screens/cook_mode_page.dart`, `_settledPage`). These parts were written with AI assistance (Claude) and are marked with comments in the code.

---

## Future improvements

- **Water reminder** (suggested by Iroda Xasanova): a gentle notification to drink water during the day. Not built yet; the water log already exists, so the reminder would reuse it.
