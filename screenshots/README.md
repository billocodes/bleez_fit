# App screenshots

Screenshots of the app (bundle `com.example.bleezCalai`) running on the iPhone 18 Pro simulator, taken on Dec 7, 2026.

All images are full-resolution PNGs at 1206 × 2622 px (402 × 874 pt at 3x).

## Screenshots

| File | Screen | What it shows |
|---|---|---|
| `01-home.png` | Home | Greeting, calories-left ring (1311 kcal left, 1419 / 2730) and macro bars for protein, carbs and fat |
| `02-sleep.png` | Sleep (top) | "Sleep now" and "Add a night" buttons, last-night card (8h 00m, Excellent) and the 5-week Quality Grid |
| `03-sleep-stats.png` | Sleep (scrolled) | Grid legend, stat cards (7h 06m average sleep, 23:51 average bedtime, 7-night 7h+ streak) and the "About Sleep Health" tips |
| `04-sleep-history.png` | Sleep (history) | The last 10 nights with times, durations and colour-coded bars |
| `05-add-a-night.png` | Add a night sheet | Manual entry for bedtime and wake-up time with a running total |
| `06-cook.png` | Cook | Food suggestions: pantry summary, filters and a recipe card with macros |
| `07-settings.png` | Settings | Profile and calorie calculator inputs |

## How these were set up

- **Status bar:** set with `xcrun simctl status_bar` to show 9:41, full cellular signal, full Wi-Fi and a 100% battery that isn't charging. These are simulator settings, not part of the app.
- **Sleep data is demo data:**
  - One night (Dec 7, 01:16 to 09:16) was logged through the app's "Add a night" form.
  - The other 34 nights (Nov 3 to Dec 6) were random values written straight into the app's local database (the `sleep_logs` table in `gaintrack.db`) for this demo.
  - None of these are real sleep records.
- **Other tabs:** the Home, Cook and Settings data was already in the app and was not changed.
- **One code fix before the final shots:** the Cook and Settings app bars now set `systemOverlayStyle: SystemUiOverlayStyle.dark` (in `lib/screens/food_suggest.dart` and `lib/screens/settings_screen.dart`). Before this fix the status bar on those two screens was white on a white background. `06-cook.png` and `07-settings.png` were retaken after the fix.

## Profile details

`07-settings.png` shows demo values (Alex, 20, 175 cm, 62 kg), typed in only for the screenshot and not saved. The greeting in `01-home.png` shows the author's first name.

## Issues seen while capturing

1. **Fixed: the status bar was missing on Cook and Settings.** Both screens use a transparent `AppBar`, so Flutter picked white status bar icons, which didn't show on the light background. The fix sets a dark status bar style on those app bars.
2. **The tab bar hides a fifth tab.** A tab starting with "N" sits behind the floating **+** button, so only Home, Sleep, Cook and Settings can be fully seen.
3. **The tab bar covers content.** The floating tab bar and **+** button overlap the bottom of each screen, such as the grid legend and stat cards on Sleep and the Water row on Home. The scroll views likely need bottom padding equal to the tab bar's height.
4. **The last-night card gives a mixed message.** It rates 8h 00m as "Excellent" but also says "1h 00m short of goal" (the goal is 9h).
5. **The duration counter animates.** Right after the Sleep tab opens, the ring counts up and briefly reads "7h 59m" before it settles on 8h 00m. Wait a second before taking screenshots of it.
