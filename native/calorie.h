// calorie.h - daily calorie and macro calculator (we call it the "calorie coach").
// Pure C++, no Flutter code. Steps: check the input, calculate BMR, use the activity level to get
// TDEE, choose the speed of weight change (with safety limits), calculate calories, macros,
// water and sleep, and finally a confidence score.
#ifndef CALORIE_H
#define CALORIE_H
#include <string>

// sex: 0 = male, 1 = female            age: years (15..90)
// bodyFatPct: 0 or less = unknown      activity: 0 sedentary .. 4 very active
// workoutsPerWeek: 0..14               goal: 0 lose, 1 maintain, 2 gain, 3 auto
//   (auto = decide from targetWeightKg)
// targetWeightKg: 0 = none             daysToTarget: 0 = no deadline
//
// Returns text lines:
//   R|status|confidence|method|bmr|tdee|kcal|protein|carbs|fat|waterMl|sleepH|kgPerWeek|weeks|bmi|activityMult
//   W|code|message               (zero or more warnings / reasons)
// status: OK         good answer, use it
//         ADJUSTED   good answer, but the goal was made safer / slower
//         UNRELIABLE formulas are weak for this person, so a second opinion (AI) may help
//         BLOCKED    unsafe request (for example a diet while underweight), so we give no numbers
//         INVALID    impossible input (for example height 20 cm), the user must fix it
// confidence: 0..100. The app treats < 70 as "not good enough".
std::string calcTargets(int sex, int age, double heightCm, double weightKg,
                        double bodyFatPct, int activity, int workoutsPerWeek,
                        int goal, double targetWeightKg, int daysToTarget);

// Checks targets that came from somewhere else (for example an AI answer) to see if they are safe.
// Returns an empty string if they look fine, otherwise lines:  E|code|message
std::string checkTargets(int sex, int age, double weightKg,
                         double kcal, double protein, double carbs, double fat);

#endif
