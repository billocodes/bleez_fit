// recipe_engine.h - Flowchart D: filter, score and rank recipes.
#ifndef RECIPE_ENGINE_H
#define RECIPE_ENGINE_H
#include <string>

// The targets are what the user still needs for this one meal.
// maxMissing is the most ingredients the user agrees to buy for one meal.
//   0 means only recipes made fully from what is already in the pantry.
// Cooking tools are always checked: a recipe that needs a tool the user does
// not have is never returned. Diet and allergy flags are always checked too.
// Returns one line for each meal, with 13 fields separated by '|':
// id|name|kcal|protein|carbs|fat|coverage%|score|used|missing|cuisine|minutes|prep
std::string suggestMeals(int toolFlags, int avoidFlags,
                         double targetKcal, double targetProtein,
                         double targetCarbs, double targetFat,
                         int topN, int maxMissing);

#endif
