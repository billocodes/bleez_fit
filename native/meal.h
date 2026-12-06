// meal.h - food calorie calculator: reads a meal written as normal text (for example
// "2 eggs, 150g rice and a banana") and adds up calories and macros using our built-in food table.
// Pure C++, no Flutter code. Steps: split the text into items, read the amount and unit,
// find the food (exact, alias, plural, contains or typo match), convert to grams,
// calculate nutrition, and give a confidence score.
#ifndef MEAL_H
#define MEAL_H
#include <string>

struct MealFood {
    const char* name;                  // lowercase
    double kcal, protein, carbs, fat;  // per 100 g
    double defaultG;                   // typical portion when no amount is given
    double pieceG;                     // grams of ONE piece / slice / can (0 = unknown)
    double cupG;                       // grams in one cup (0 = unknown)
    double tbspG;                      // grams in one tablespoon (0 = use cup/16)
};
struct MealAlias { const char* from; const char* to; };

extern const MealFood  MEAL_FOODS[];
extern const int       NUM_MEAL_FOODS;
extern const MealAlias MEAL_ALIASES[];
extern const int       NUM_MEAL_ALIASES;

// Returns text lines:
//   R|status|confidence|kcal|protein|carbs|fat|totalGrams
//   D|short description of what was understood
//   I|food|typed text|grams|kcal|protein|carbs|fat|matchKind|amountKind   (one per food)
//   U|text the engine did not recognise                                    (zero or more)
//   W|code|message                                                         (zero or more)
// status: OK       everything recognised
//         PARTIAL  some parts recognised, some not (numbers cover only the known part)
//         UNKNOWN  nothing recognised
//         EMPTY    no text
// matchKind: EXACT, ALIAS, PLURAL, CONTAINS, FUZZY
// amountKind: EXACT (grams/ml/oz given), UNIT (cups, pieces, slices...), DEFAULT (assumed)
// confidence 0..100; the app treats status OK and >= 70 as "good".
std::string analyzeMeal(const std::string& text);

#endif
