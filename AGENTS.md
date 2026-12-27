# AGENTS.md

Małe narzędzie PowerShell do wysyłania alertów na Telegram po nieudanych logowaniach w Windows (hasło / Windows Hello PIN / biometria).

## Struktura

- `install.ps1` - jedyny skrypt instalacyjny, monitorujący i odinstalowujący (`-Mode Install|Watch|Uninstall`, `-TriggerEventId`).
- `docs/images/01-telegram-botfather.png` ... `07-telegram-result.png` - zrzuty ekranu do instrukcji.
- `README.md` - poradnik instalacji krok po kroku dla użytkownika końcowego (zachowuj prosty, nietechniczny język).
- `tests/no-em-dash.test.mjs` - test zakazu długich pauz (`U+2014`).

## Ograniczenia techniczne

- Wymaga **Windows PowerShell 5.1 Desktop** (`#Requires -Version 5.1`, `#Requires -PSEdition Desktop`, `WindowsPowerShell\v1.0\powershell.exe`) - nie używaj API dostępnych wyłącznie w PowerShell 7 (`pwsh`).
- Token bota jest szyfrowany przez DPAPI per konto (`ConvertFrom-SecureString`).
- Cooldown alertów wynosi 15 s; lokalny plik zdjęcia jest usuwany w bloku `finally`.
- Obsługiwane zdarzenia Windows: `Security` `4625` / `4629`, `Microsoft-Windows-Biometrics/Operational` `1002` / `1005`.
- Zadanie Harmonogramu: `WindowsCameraLoginCatch-<UserSID>`.
- W `%LOCALAPPDATA%\WindowsCameraLoginCatch\` znajdują się `events.log` i `last-alert.txt`. Podkatalog o nazwie wygenerowanej z GUID zawiera `install.ps1` i `config.json`.
- Ręczne wpisanie `Chat ID` obsługuje także ujemne identyfikatory grup Telegram.

## Weryfikacja

```bash
node --test
```
