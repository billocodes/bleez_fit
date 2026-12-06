// main.cpp - the console version of my program, used for the live demo.
// It calls the same bf_ functions that my Flutter app calls, so it's easier to test the C++ engine without the app.
#include <iostream>
#include <string>
#include <limits>
#include <cstdlib>
#include "bleez_ffi.h"
#include "food_data.h"
using namespace std;

const char* PROFILE_FILE = "kitchen_profile.txt";

// Asks again until the user types a whole number between low and high (input validation).
int readChoice(int low, int high) {
    int value;
    while (!(cin >> value) || value < low || value > high) {
        if (cin.eof()) exit(0);                       // if the input is closed (end of file) we stop, otherwise this loop would never end
        cout << "Please enter a number from " << low << " to " << high << ": ";
        cin.clear();
        cin.ignore(numeric_limits<streamsize>::max(), '\n');
    }
    cin.ignore(numeric_limits<streamsize>::max(), '\n');
    return value;
}

int kitchenSetup() {
    int tools = 0;
    while (tools == 0) {
        cout << "Cooking tools (comma separated: stove, oven, microwave, blender, air fryer, grill, rice cooker): ";
        string line;
        if (!getline(cin, line)) exit(0);             // stop if there is no more input
        tools = bf_tools_from_csv(line.c_str());
        if (tools == 0) cout << "Hint: pick at least one tool.\n";
    }
    bf_profile_save(PROFILE_FILE, tools);
    cout << "Kitchen saved (flags = " << tools << ").\n";
    return tools;
}

int main() {
    cout << "=== Bleez Fit: food suggestion engine ===\n";
    int tools = bf_profile_load(PROFILE_FILE);          // no saved profile file means the user opens the program for the first time
    if (tools < 0) { cout << "First launch!\n"; tools = kitchenSetup(); }
    else cout << "Kitchen profile loaded (flags = " << tools << ").\n";

    cout << "Avoid (meat, fish, dairy, gluten, nuts, egg, vegetarian, vegan; Enter = none): ";
    string avoidText;
    getline(cin, avoidText);
    int avoid = bf_avoid_from_csv(avoidText.c_str());

    bool running = true;
    while (running) {
        cout << "\n1) Enter pantry  2) Suggest meals  3) Cook a meal  4) Calorie coach  0) Exit\nChoice: ";
        int choice = readChoice(0, 4);
        if (choice == 0) running = false;
        else if (choice == 1) {
            cout << "Items (name or name:grams, separated by ;): ";
            string raw;
            getline(cin, raw);
            int ok = bf_pantry_sync(raw.c_str());
            cout << ok << " item(s) recognised.\n" << bf_pantry_report();
        } else if (choice == 4) {
            int sex, age, activity, workouts, goal, days;
            double h, w, bf, target;
            cout << "sex(0=m,1=f) age height_cm weight_kg bodyfat%(0=unknown): ";
            cin >> sex >> age >> h >> w >> bf;
            cout << "activity(0-4) workouts/week goal(0 lose,1 keep,2 gain,3 auto) target_kg(0=none) days(0=none): ";
            cin >> activity >> workouts >> goal >> target >> days;
            cin.ignore(numeric_limits<streamsize>::max(), '\n');
            cout << bf_calc_targets(sex, age, h, w, bf, activity, workouts, goal, target, days);
        } else if (choice == 3) {
            cout << "Recipe id (from the suggestions, 0-" << NUM_RECIPES - 1 << "): ";
            int id = readChoice(0, NUM_RECIPES - 1);
            cout << "Servings (1-12): ";
            int servings = readChoice(1, 12);
            cout << bf_cook_guide(id, servings);
        } else {
            double kcal, p, c, f;
            cout << "Targets for this meal (kcal protein carbs fat): ";
            while (!(cin >> kcal >> p >> c >> f) || kcal <= 0 || p < 0 || c < 0 || f < 0) {
                if (cin.eof()) exit(0);
                cout << "Four non-negative numbers (kcal > 0), please: ";
                cin.clear();
                cin.ignore(numeric_limits<streamsize>::max(), '\n');
            }
            cin.ignore(numeric_limits<streamsize>::max(), '\n');

            cout << "Most products you are willing to buy (0 = only what you have): ";
            int maxMissing = readChoice(0, 5);

            string result = bf_suggest(tools, avoid, kcal, p, c, f, 5, maxMissing);
            if (result.empty()) cout << "No matches. Add more products or allow buying more.\n";
            else {
                cout << "id|name|kcal|P|C|F|coverage%|score|used|missing|cuisine|min|prep\n" << result;
            }
        }
    }
    return 0;
}


