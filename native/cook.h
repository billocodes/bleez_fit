// cook.h - step-by-step cooking guide for one recipe (used by "cook mode").
#ifndef COOK_H
#define COOK_H
#include <string>

// Builds a text guide for recipe `recipeId`, scaled to `servings` people.
// Lines:  H|name|servings|minutes|cuisine|tools
//         I|ingredient|grams            (one per ingredient, scaled)
//         S|step text|timer seconds     (0 = no timer)
// Returns "" if recipeId is invalid.
std::string buildCookGuide(int recipeId, int servings);

// Finds the first "N minutes" or "N seconds" in a step and returns seconds (0 if none).
int findTimerSeconds(const std::string& step);

#endif
