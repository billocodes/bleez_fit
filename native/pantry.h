// pantry.h - Flowchart C: pantry sync (clean the text, match the food name, read the quantity).
#ifndef PANTRY_H
#define PANTRY_H
#include <string>
#include "food_data.h"

extern double pantryGrams[NUM_FOODS];   // grams of each food the user has (0 means none)
extern std::string pantryReport;        // text report with one line for each item the user typed

int syncPantry(const std::string& raw); // returns how many items were found in the food list

#endif
