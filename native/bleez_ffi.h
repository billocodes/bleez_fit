// bleez_ffi.h - the only file the Flutter (Dart) app uses. It has plain C functions
// (no classes, no std::string) because dart:ffi can only call C-style functions.
#ifndef BLEEZ_FFI_H
#define BLEEZ_FFI_H

#ifdef __cplusplus
#define BF_EXTERN extern "C"
#else
#define BF_EXTERN
#endif

// These attributes stop the iOS/Android linker from removing the functions,
// because nothing inside the C++ code calls them directly.
#define BF_API BF_EXTERN __attribute__((visibility("default"))) __attribute__((used))

BF_API int         bf_tools_from_csv(const char* csv);
BF_API int         bf_avoid_from_csv(const char* csv);
BF_API int         bf_profile_save(const char* path, int toolFlags);
BF_API int         bf_profile_load(const char* path);   // -1 = first launch
BF_API int         bf_pantry_sync(const char* raw);
BF_API const char* bf_pantry_report(void);
// Cooking guide for cook mode (see cook.h for the line format).
BF_API const char* bf_cook_guide(int recipeId, int servings);
// Calorie coach (see calorie.h for the line format).
BF_API const char* bf_calc_targets(int sex, int age, double heightCm, double weightKg,
                                   double bodyFatPct, int activity, int workoutsPerWeek,
                                   int goal, double targetWeightKg, int daysToTarget);
// empty string = numbers look fine, otherwise E|code|message lines.
BF_API const char* bf_check_targets(int sex, int age, double weightKg,
                                    double kcal, double protein, double carbs, double fat);
// Food calorie calculator: reads a meal written as text and gives calories and macros (see meal.h).
BF_API const char* bf_analyze_meal(const char* text);
BF_API const char* bf_suggest(int toolFlags, int avoidFlags,
                              double kcal, double protein, double carbs, double fat,
                              int topN, int maxMissing);

#endif
