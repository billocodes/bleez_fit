#include "text_utils.h"
#include <cctype>

// "  Chicken   BREAST " -> "chicken breast"
std::string cleanText(const std::string& raw) {
    std::string out;
    bool lastWasSpace = true;                 // starts as true so the spaces at the beginning are skipped
    for (int i = 0; i < (int)raw.length(); i++) {
        char c = raw[i];
        if (isspace((unsigned char)c)) {
            if (!lastWasSpace) { out += ' '; lastWasSpace = true; }
        } else {
            out += (char)tolower((unsigned char)c);
            lastWasSpace = false;
        }
    }
    if (!out.empty() && out[out.length() - 1] == ' ')   // remove the extra space left at the end
        out.erase(out.length() - 1);
    return out;
}

static int min3(int a, int b, int c) {
    int m = a;
    if (b < m) m = b;
    if (c < m) m = c;
    return m;
}

// Edit distance (Levenshtein): the smallest number of changes (add a letter, delete a letter
// or change a letter) needed to turn word a into word b. d[i][j] is the distance between
// the first i letters of a and the first j letters of b. We use it to fix typos like "tomatto".
int editDistance(const std::string& a, const std::string& b) {
    const int MAXLEN = 32;
    int n = a.length(), m = b.length();
    if (n >= MAXLEN || m >= MAXLEN) return 99;      // a word this long is not a food name, so return a big number
    int d[MAXLEN][MAXLEN];
    for (int i = 0; i <= n; i++) d[i][0] = i;       // i letters to nothing needs i deletions
    for (int j = 0; j <= m; j++) d[0][j] = j;       // nothing to j letters needs j insertions
    for (int i = 1; i <= n; i++) {
        for (int j = 1; j <= m; j++) {
            int cost = (a[i - 1] == b[j - 1]) ? 0 : 1;
            d[i][j] = min3(d[i - 1][j] + 1,         // delete a letter
                           d[i][j - 1] + 1,         // insert a letter
                           d[i - 1][j - 1] + cost); // change a letter (or keep it if it is the same)
        }
    }
    return d[n][m];
}

// Cuts the text at every separator character and saves the pieces in parts[].
// Example: "a;b;c" gives 3 parts. Returns how many parts were saved.
int splitBy(const std::string& text, char sep, std::string parts[], int maxParts) {
    int count = 0;
    std::string current;
    for (int i = 0; i < (int)text.length(); i++) {
        if (text[i] == sep) {
            if (count < maxParts) parts[count++] = current;
            current = "";
        } else {
            current += text[i];
        }
    }
    if (count < maxParts) parts[count++] = current;
    return count;
}
