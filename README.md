# csr8510-bluetooth-fix
🇬🇧 English
# Bluetooth Dongle Fix

A Bash utility for Arch Linux designed to help fix Bluetooth connectivity issues with certain USB Bluetooth adapters, including devices reporting USB ID `0a12:0001`.

### ⚠️ Important Notice

⚠️ THIS SCRIPT RUNS COMMANDS WITH SUDO PRIVILEGES! USE AT YOUR OWN RISK!

This project is still a work in progress and has not been tested on every system or hardware configuration. **I cannot guarantee that it will work on every PC, Bluetooth adapter, kernel version, or Linux installation.**

Some features may not work as expected, and the automatic driver installation may fail on unsupported or untested kernel versions. Use this script at your own risk, review the code before running it with `sudo`, and make sure you understand the changes it may make to your system.

This project is primarily intended for Arch Linux. Other distributions are not fully supported.

### Features

- Interactive menu with English as the default language and an optional Russian interface.
- Bluetooth device selection.
- A2DP profile and codec selection from the options exposed by your audio system.
- Bluetooth driver reload and diagnostic utilities.
- Dependency installation assistance for Arch Linux.
- An experimental option to download, build, and install a driver fix using DKMS.

### Acknowledgements

Special thanks to (https://github.com/hhsnake/csr8510-fix) repository for their work on the Bluetooth driver fix and for providing a foundation for the automated installation feature.

This project builds upon that work and provides an additional interactive interface and installation workflow.

### Disclaimer

This is an unofficial community project and is not affiliated with or endorsed by the Linux kernel developers, Arch Linux, or the maintainers of the referenced repository.
🇷🇺 Русский
# Bluetooth Dongle Fix

Bash-скрипт для Arch Linux, предназначенный для устранения проблем с подключением Bluetooth у некоторых USB-адаптеров, включая устройства, определяющиеся с USB ID `0a12:0001`.

### ⚠️ Важное предупреждение

⚠️ЭТОТ СКРИПТ ЗАПУСКАЕТСЯ С ПРАВАМИ SUDO!!! ИСПОЛЬЗУЙТЕ НА СВОЙ СТРАХ И РИСК!

Проект всё ещё находится в разработке и не был протестирован на всех системах и конфигурациях оборудования. **Я не гарантирую его работу на каждом компьютере, Bluetooth-адаптере, ядре или установке Linux.**

Некоторые функции могут работать не так, как ожидается, а автоматическая установка драйвера может завершиться ошибкой на неподдерживаемых или непроверенных версиях ядра. Используйте скрипт на свой страх и риск, проверяйте код перед запуском с `sudo` и убедитесь, что понимаете, какие изменения он может внести в систему.

Проект в первую очередь предназначен для Arch Linux. Другие дистрибутивы не имеют полноценной поддержки.


### Благодарности

Отдельное спасибо репозиторию hhsnake/csr8510-fix (https://github.com/hhsnake/csr8510-fix) за работу над исправлением Bluetooth-драйвера и основу для функции автоматической установки.

Этот проект использует наработки указанного репозитория и дополняет их собственным интерактивным интерфейсом и процессом установки.

### Отказ от ответственности

Это неофициальный проект сообщества. Он не связан с разработчиками ядра Linux, командой Arch Linux или сопровождающими указанного репозитория и не одобрен ими.
