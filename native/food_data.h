// food_data.h - the "database": foods, recipes, aliases, and bit flags.
#ifndef FOOD_DATA_H
#define FOOD_DATA_H

// ---- Bit flags (one bit per option, so many options fit in one int) ----
// What a food or recipe contains is also what a user may want to avoid.
const int AVOID_MEAT   = 1;   // binary 000001
const int AVOID_FISH   = 2;   // binary 000010  (fish and seafood)
const int AVOID_DAIRY  = 4;   // binary 000100
const int AVOID_GLUTEN = 8;   // binary 001000
const int AVOID_NUTS   = 16;  // binary 010000
const int AVOID_EGG    = 32;  // binary 100000

// Cooking tools the user owns / a recipe needs (0 = no tool needed).
const int TOOL_STOVE      = 1;
const int TOOL_OVEN       = 2;
const int TOOL_MICROWAVE  = 4;
const int TOOL_BLENDER    = 8;
const int TOOL_AIRFRYER   = 16;
const int TOOL_GRILL      = 32;
const int TOOL_RICECOOKER = 64;

// Food ids are the positions in the FOODS array. The enum gives them readable names,
// so a recipe can write CHICKEN_BREAST instead of 0.
// New foods should be added at the end (before FOOD_COUNT) so the old ids do not change.
// The app finds foods by name, so the order does not matter there.
// FOOD_COUNT must stay last because it gives us the number of foods.
enum FoodId {
    CHICKEN_BREAST, GROUND_BEEF, STEAK, SALMON, SHRIMP, EGGS, TOFU, TURKEY,
    BACON, CANNED_TUNA, BEANS, CHICKPEAS, LENTILS, COTTAGE_CHEESE,
    RICE, PASTA, BREAD, POTATOES, SWEET_POTATOES, OATS, TORTILLAS, NOODLES,
    QUINOA, CORN,
    BROCCOLI, CARROTS, TOMATOES, SPINACH, ONION, GARLIC, BELL_PEPPER,
    CUCUMBER, MUSHROOMS, AVOCADO, LETTUCE, CHILI,
    BANANA, APPLE, BERRIES, ORANGE, GRAPES, MANGO, PINEAPPLE,
    MILK, GREEK_YOGURT, CHEESE, BUTTER, CREAM,
    OLIVE_OIL, PEANUT_BUTTER, HONEY, SOY_SAUCE, HOT_SAUCE, SALSA,
    SALAD_DRESSING, NUTS, PROTEIN_POWDER,
    TOMATO_PASTE, CREAM_CHEESE, PARMESAN,
    // Added after classmate feedback (Iroda Xasanova): more fridge items.
    CABBAGE, ZUCCHINI, EGGPLANT, GREEN_PEAS, CAULIFLOWER, PUMPKIN,
    MOZZARELLA, BULGUR, DATES, SARDINES, LEMON, BEETS,
    FOOD_COUNT
};

const int NUM_FOODS = FOOD_COUNT;
const int MAX_INGREDIENTS = 10;

// A food: nutrition values are per 100 g.
struct Food {
    const char* name;      // lowercase, same words as the app's catalog
    double kcal, protein, carbs, fat;
    int contains;          // AVOID_* flags this food carries
    double defaultGrams;   // used when the user gives no quantity
    bool staple;           // basic staple (cooking oil): not counted as "missing"
};

struct Ingredient {
    int foodId;            // index into FOODS
    double grams;          // grams needed for the WHOLE recipe
};

struct Recipe {
    const char* name;
    int servings;
    int toolsNeeded;       // TOOL_* flags (0 = no tools needed)
    const char* cuisine;
    int minutes;           // rough prep + cook time
    const char* prep;      // cooking steps separated by ';' (never use '|' in text)
    int count;             // how many ingredients are really used
    Ingredient items[MAX_INGREDIENTS];
};

struct Alias {             // "tomato" -> "tomatoes"
    const char* from;
    const char* to;
};

extern const Food   FOODS[NUM_FOODS];
extern const Recipe RECIPES[];
extern const int    NUM_RECIPES;
extern const Alias  ALIASES[];
extern const int    NUM_ALIASES;

#endif