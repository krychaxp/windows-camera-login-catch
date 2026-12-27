# Windows Camera Login Catch

Gdy na zablokowanym laptopie ktoś wpisze błędne hasło lub PIN albo Windows Hello odrzuci odcisk palca lub twarz, dostaniesz powiadomienie na Telegram. Skrypt dołączy jedno zdjęcie z kamery. Jeśli kamera będzie niedostępna, wyśle sam tekst. Alert biometryczny działa, gdy Windows zapisze odrzucenie w dzienniku zdarzeń.

## 1. Przygotuj Telegram

Jeśli pierwszy raz używasz Telegrama, zainstaluj aplikację na telefonie i załóż konto. Żeby łatwo skopiować token bez przepisywania go z telefonu, otwórz potem Telegram w przeglądarce na laptopie. [Pobierz Telegram](https://telegram.org/apps) · [Otwórz Telegram w przeglądarce](https://web.telegram.org/)

1. Otwórz czat z oficjalnym botem do tworzenia botów. Kliknij **Start**, jeśli widzisz ten przycisk, i wyślij `/newbot`. [Otwórz @BotFather](https://t.me/BotFather)
2. Podaj nazwę, np. `Alerty z laptopa`, a potem nazwę użytkownika kończącą się na `bot`, np. `MojeAlertyLaptopaBot`. Jeśli jest zajęta, wybierz inną (np. dopisz cyfry).

   ![Utwórz własnego bota w rozmowie z @BotFather](docs/images/01-telegram-botfather.png)

3. `@BotFather` odeśle link do Twojego nowego bota i **token**, czyli długi klucz zaczynający się od cyfr i dwukropka. Przygotuj go do skopiowania. Traktuj go jak hasło.

   ![Znajdź link do swojego bota oraz długi kod (token)](docs/images/02-telegram-token.png)

4. Kliknij otrzymany link do **swojego nowego bota** i naciśnij **Start**. Jeśli czat jest już otwarty, wyślij `/start`. W tym czacie będą pojawiały się alerty.

   ![Otwórz czat ze swoim nowym botem i kliknij START](docs/images/03-telegram-start-bot.png)

## 2. Zainstaluj na laptopie

Potrzebujesz dostępu do Internetu i konta Windows z uprawnieniami administratora. Instalator wymaga Windows PowerShell 5.1 (edycja Desktop). Na tym koncie otwórz menu **Start** i wpisz `Windows PowerShell`. Kliknij **Uruchom jako administrator** (lub kliknij wynik prawym przyciskiem i wybierz tę opcję). Jeśli Windows zapyta, czy zezwolić na zmiany, kliknij **Tak**.

![Otwórz Windows PowerShell jako administrator i kliknij Tak](docs/images/04-windows-powershell-uac.png)

Skopiuj całą linię z ramki (kliknij ikonę dwóch kwadracików w prawym górnym rogu ramki), wklej ją do okna PowerShell klawiszami **Ctrl + V** (lub prawym przyciskiem myszy) i naciśnij **Enter**.

```powershell
$installer = Join-Path $env:TEMP ([guid]::NewGuid().ToString('N') + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -Uri 'https://raw.githubusercontent.com/krychaxp/windows-camera-login-catch/master/install.ps1' -OutFile $installer -ErrorAction Stop; & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $installer } finally { Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue }
```

![Skopiuj całe polecenie jednym kliknięciem](docs/images/05-github-copy-command.png)

1. Gdy PowerShell zapyta o **Token bota z @BotFather**, wróć do wiadomości od `@BotFather` w Telegramie i skopiuj cały token. Wklej go do PowerShella i naciśnij **Enter**. PowerShell ukrywa wklejone znaki (zobaczysz same gwiazdki `****` - to normalne).
2. Przy pytaniu **Chat ID** nic nie wpisuj - naciśnij **Enter**. Instalator sam znajdzie Twój prywatny czat z botem. Jeśli znasz numer czatu, możesz go wpisać ręcznie.
3. Gdy PowerShell pokaże **Gotowe**, możesz zamknąć okno i sprawdzić, czy na czacie z Twoim botem pojawiła się wiadomość testowa.

![Wklej polecenie, token i zatwierdź klawiszem Enter w oknie PowerShell](docs/images/06-powershell-install.png)

Jeśli instalator nie znalazł czatu, wyślij nową wiadomość do swojego bota i wklej polecenie instalacji jeszcze raz. Jeśli bot ma kilka prywatnych czatów, utwórz nowego bota tylko do alertów lub podaj numer właściwego czatu.

## 3. Sprawdź alert ze zdjęciem

1. Naciśnij **Win + L**, żeby zablokować ekran.
2. Wpisz raz błędny PIN lub hasło. Jeśli sprawdzasz biometrię, poczekaj na komunikat Windows Hello o nierozpoznaniu odcisku lub twarzy. Odczekaj kilka sekund, a potem odblokuj komputer.
3. Sprawdź czat z botem. Powinien pojawić się alert ze zdjęciem albo wiadomość, że kamera była niedostępna.

![Powiadomienia w Telegramie: wiadomość testowa i alert ze zdjęciem](docs/images/07-telegram-result.png)

Alerty działają po zablokowaniu ekranu, kiedy nadal jesteś zalogowany do Windows. Jeśli przychodzi sam tekst, sprawdź w ustawieniach prywatności Windows, czy aplikacje klasyczne mają dostęp do kamery. Kolejny alert może pojawić się najwcześniej po 15 sekundach.

Zdjęcie trafia na skonfigurowany czat Telegram. Plik lokalny jest usuwany po próbie wysłania. Token jest szyfrowany dla konta Windows podczas instalacji.

Jeśli alert nie dotarł, naciśnij **Win + R**, wpisz `%LOCALAPPDATA%\WindowsCameraLoginCatch` i naciśnij **Enter**. W pliku `events.log` znajdziesz informacje o wysłanych alertach i ewentualnych błędach, jeśli skrypt je zapisał.

## Odinstalowanie

Uruchom Windows PowerShell jako administrator na tym samym koncie i wklej poniższą linię.

```powershell
$installer = Join-Path $env:TEMP ([guid]::NewGuid().ToString('N') + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -Uri 'https://raw.githubusercontent.com/krychaxp/windows-camera-login-catch/master/install.ps1' -OutFile $installer -ErrorAction Stop; & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $installer -Mode Uninstall } finally { Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue }
```

Odinstalowanie usuwa zadanie Harmonogramu, ustawienia i lokalne logi. Windows nadal rejestruje nieudane logowania w dzienniku zabezpieczeń.

## Dla osób edytujących repozytorium

Polecenie `node --test` sprawdza teksty skryptu i dokumentacji. Nie uruchamia instalatora ani kamery.

## Licencja

[MIT](LICENSE)
