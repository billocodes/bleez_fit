#include "bleez_ffi.h"
#include "kitchen.h"
#include "pantry.h"
#include "recipe_engine.h"
#include "cook.h"
#include "calorie.h"
#include "meal.h"
#include <string>

// Every function returns a pointer to this one shared string. The caller must copy the
// text right away, because the next function call overwrites it.
static std::string outputBuffer;

// Turns a possible null pointer into an empty string so the program does not crash.
static std::string safe(const char* text) { return text ? std::string(text) : std::string(); }

int bf_tools_from_csv(const char* csv)  { return toolFlagsFromCsv(safe(csv)); }
int bf_avoid_from_csv(const char* csv)  { return avoidFlagsFromCsv(safe(csv)); }
int bf_profile_save(const char* path, int toolFlags) { return saveProfile(safe(path), toolFlags) ? 1 : 0; }
int bf_profile_load(const char* path)   { return loadProfile(safe(path)); }
int bf_pantry_sync(const char* raw)     { return syncPantry(safe(raw)); }

const char* bf_pantry_report(void) {
    outputBuffer = pantryReport;
    return outputBuffer.c_str();
}

const char* bf_suggest(int toolFlags, int avoidFlags,
                       double kcal, double protein, double carbs, double fat,
                       int topN, int maxMissing) {
    outputBuffer = suggestMeals(toolFlags, avoidFlags, kcal, protein, carbs, fat, topN, maxMissing);
    return outputBuffer.c_str();
}

const char* bf_cook_guide(int recipeId, int servings) {
    outputBuffer = buildCookGuide(recipeId, servings);
    return outputBuffer.c_str();
}

const char* bf_calc_targets(int sex, int age, double heightCm, double weightKg,
                            double bodyFatPct, int activity, int workoutsPerWeek,
                            int goal, double targetWeightKg, int daysToTarget) {
    outputBuffer = calcTargets(sex, age, heightCm, weightKg, bodyFatPct, activity,
                               workoutsPerWeek, goal, targetWeightKg, daysToTarget);
    return outputBuffer.c_str();
}

const char* bf_check_targets(int sex, int age, double weightKg,
                             double kcal, double protein, double carbs, double fat) {
    outputBuffer = checkTargets(sex, age, weightKg, kcal, protein, carbs, fat);
    return outputBuffer.c_str();
}

const char* bf_analyze_meal(const char* text) {
    outputBuffer = analyzeMeal(safe(text));
    return outputBuffer.c_str();
}
