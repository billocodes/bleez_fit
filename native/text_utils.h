// text_utils.h - small helper functions for strings (Week 11: string class and functions).
#ifndef TEXT_UTILS_H
#define TEXT_UTILS_H
#include <string>

std::string cleanText(const std::string& raw);   // removes extra spaces and makes the text lowercase
int editDistance(const std::string& a, const std::string& b);  // how different two words are (uses a 2D array)
int splitBy(const std::string& text, char sep, std::string parts[], int maxParts);

#endif
