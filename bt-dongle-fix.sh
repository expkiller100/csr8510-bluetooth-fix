#!/usr/bin/env bash
# Bluetooth Dongle Fix — experimental driver helper and A2DP profile selector
# A2DP profiles are read from the profiles exposed by PipeWire/PulseAudio for
# each connected Bluetooth audio card. This does not add codecs missing from
# the installed audio stack or codecs unsupported by the headphones.

set -u

KVER="$(uname -r)"
# The currently running kernel is the target kernel, not a hard-coded version.
KERNEL_BASE="${KVER%%-*}"
SRC="${BT_DONGLE_FIX_SRC:-}"
if [[ -z "$SRC" ]]; then
    for candidate in \
        "$HOME/build/linux-$KVER/drivers/bluetooth" \
        "$HOME/build/linux-$KERNEL_BASE/drivers/bluetooth" \
        "$HOME/build/linux-$KVER/src/linux-$KERNEL_BASE/drivers/bluetooth" \
        "$HOME/build/linux-$KVER/src/linux-$KVER/drivers/bluetooth"; do
        if [[ -d "$candidate" ]]; then SRC="$candidate"; break; fi
    done
fi
DST="/lib/modules/$KVER/updates"
CONFIG_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}"
APP_CONFIG="$CONFIG_ROOT/bt-dongle-fix"
LANG_FILE="$APP_CONFIG/language"
AAC05="$CONFIG_ROOT/wireplumber/wireplumber.conf.d/99-bt-aac-only.conf"
AAC04="$CONFIG_ROOT/wireplumber/bluetooth.lua.d/99-bt-aac-only.lua"
MODULES=(btusb btmtk btintel btrtl btbcm)
UI_LANG="en"
BT_CARDS=()
SELECTED_CARD=""
SELECTED_ADDRESS=""
SELECTED_NAME=""
PROFILE_NAMES=()
PROFILE_LABELS=()

if [[ -r "$LANG_FILE" ]]; then
    read -r UI_LANG < "$LANG_FILE" || true
fi
[[ "$UI_LANG" == "ru" ]] || UI_LANG="en"

msg() {
    if [[ "$UI_LANG" == "ru" ]]; then
        printf '%s' "$2"
    else
        printf '%s' "$1"
    fi
}

say() { printf '%s\n' "$(msg "$1" "$2")"; }
pause_screen() { read -r -p "$(msg 'Press Enter to continue...' 'Нажми Enter, чтобы продолжить...')" _ || true; }

save_language() {
    mkdir -p "$APP_CONFIG" || return 1
    printf '%s\n' "$UI_LANG" > "$LANG_FILE"
}

language_menu() {
    local choice
    while true; do
        echo
        echo "Language"
        echo "1) English"
        echo "2) Русский"
        echo "0) $(msg 'Back' 'Назад')"
        read -r -p "$(msg 'Choose language: ' 'Выбери язык: ')" choice || return
        case "$choice" in
            1) UI_LANG="en"; save_language; say 'Language set to English.' 'Язык установлен: английский.'; return ;;
            2) UI_LANG="ru"; save_language; say 'Language set to Russian.' 'Язык установлен: русский.'; return ;;
            0) return ;;
            *) say 'Invalid choice.' 'Неверный выбор.' ;;
        esac
    done
}

restart_wireplumber() {
    if systemctl --user restart wireplumber.service >/dev/null 2>&1; then
        sleep 2
        return 0
    fi
    say 'Could not restart WirePlumber automatically. Reconnect the headphones or restart the audio session manually.' \
        'Не удалось автоматически перезапустить WirePlumber. Переподключи наушники или перезапусти аудиосессию вручную.'
    return 1
}

# Undo the AAC-only configuration created by the previous version of this
# script. If there was a config file before it was created, restore that file.
remove_old_aac_override() {
    local file backup changed=0
    for file in "$AAC05" "$AAC04"; do
        backup="$file.bt-donglefix-backup"
        if [[ -e "$backup" ]]; then
            rm -f -- "$file" || return 1
            mv -- "$backup" "$file" || return 1
            changed=1
        elif [[ -e "$file" ]]; then
            rm -f -- "$file" || return 1
            changed=1
        fi
    done

    if (( changed )); then
        say 'Removed the AAC-only override created by this tool.' 'Удалено ограничение AAC, созданное этой утилитой.'
        say 'Restarting WirePlumber so the full set of installed codecs can be exposed...' \
            'Перезапускаю WirePlumber, чтобы стали доступны все кодеки, имеющиеся в системе...'
        restart_wireplumber || return 1
    fi
    return 0
}

get_card_address() {
    local card="$1" address
    address="${card#bluez_card.}"
    address="${address//_/:}"
    printf '%s' "$address"
}

get_device_name() {
    local address="$1" info name
    info="$(bluetoothctl info "$address" 2>/dev/null || true)"
    name="$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Alias: //p' | head -n 1)"
    if [[ -z "$name" ]]; then
        name="$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Name: //p' | head -n 1)"
    fi
    [[ -n "$name" ]] || name="Bluetooth device"
    printf '%s' "$name"
}

load_bt_cards() {
    BT_CARDS=()
    if ! command -v pactl >/dev/null 2>&1; then
        say 'pactl was not found. Install/configure PipeWire with pipewire-pulse, or use your audio server’s tools.' \
            'Команда pactl не найдена. Нужен PipeWire с pipewire-pulse или инструменты твоего аудиосервера.'
        return 1
    fi
    mapfile -t BT_CARDS < <(pactl list cards short 2>/dev/null | awk '$2 ~ /^bluez_card\./ {print $2}')
    if (( ${#BT_CARDS[@]} == 0 )); then
        say 'No connected Bluetooth audio devices found. Connect the headphones first.' \
            'Подключённых Bluetooth-аудиоустройств не найдено. Сначала подключи наушники.'
        return 1
    fi
}

choose_bt_card() {
    local i choice address name
    if ! load_bt_cards; then return 1; fi

    echo
    say 'Connected Bluetooth audio devices:' 'Подключённые Bluetooth-аудиоустройства:'
    for i in "${!BT_CARDS[@]}"; do
        address="$(get_card_address "${BT_CARDS[$i]}")"
        name="$(get_device_name "$address")"
        printf '  %d) %s  [%s]\n' "$((i + 1))" "$name" "$address"
    done
    printf '  0) %s\n' "$(msg 'Back' 'Назад')"
    read -r -p "$(msg 'Choose device: ' 'Выбери устройство: ')" choice || return 1
    [[ "$choice" =~ ^[0-9]+$ ]] || { say 'Invalid choice.' 'Неверный выбор.'; return 1; }
    (( choice == 0 )) && return 1
    (( choice >= 1 && choice <= ${#BT_CARDS[@]} )) || { say 'Invalid choice.' 'Неверный выбор.'; return 1; }
    SELECTED_CARD="${BT_CARDS[$((choice - 1))]}"
    SELECTED_ADDRESS="$(get_card_address "$SELECTED_CARD")"
    SELECTED_NAME="$(get_device_name "$SELECTED_ADDRESS")"
    return 0
}

get_active_profile() {
    local card="$1"
    pactl list cards 2>/dev/null | awk -v target="$card" '
        /^Card #[0-9]+/ { found=0 }
        $1 == "Name:" && $2 == target { found=1 }
        found && /^[[:space:]]*Active Profile:/ {
            sub(/^[[:space:]]*Active Profile:[[:space:]]*/, "")
            print
            exit
        }
    '
}

load_a2dp_profiles() {
    local card="$1" rows row name label
    PROFILE_NAMES=()
    PROFILE_LABELS=()
    rows="$(pactl list cards 2>/dev/null | awk -v target="$card" '
        /^Card #[0-9]+/ { found=0; profiles=0 }
        $1 == "Name:" && $2 == target { found=1 }
        found && /^[[:space:]]*Profiles:/ { profiles=1; next }
        found && /^[[:space:]]*Active Profile:/ { profiles=0 }
        found && profiles {
            line=$0
            sub(/^[[:space:]]+/, "", line)
            if (index(line, ":") > 0) {
                pos=index(line, ":")
                prof=substr(line, 1, pos-1)
                desc=substr(line, pos+1)
                sub(/^[[:space:]]+/, "", desc)
                low=tolower(prof " " desc)
                if (low ~ /a2dp/ && low !~ /available:[[:space:]]*no/) {
                    gsub(/\|/, "/", desc)
                    print prof "|" desc
                }
            }
        }
    ')"

    while IFS='|' read -r name label; do
        [[ -n "$name" ]] || continue
        PROFILE_NAMES+=("$name")
        PROFILE_LABELS+=("$label")
    done <<< "$rows"
}

choose_a2dp_profile() {
    local active i choice profile

    if [[ -z "$SELECTED_CARD" ]] || ! pactl list cards short 2>/dev/null | awk '{print $2}' | grep -Fxq "$SELECTED_CARD"; then
        say 'Choose a Bluetooth device first.' 'Сначала выбери Bluetooth-устройство.'
        pause_screen
        return
    fi

    if ! remove_old_aac_override; then
        say 'Audio configuration could not be refreshed. Continuing with the current profile list.' \
            'Не удалось обновить настройки звука. Продолжаю с текущим списком профилей.'
    fi

    load_a2dp_profiles "$SELECTED_CARD"
    if (( ${#PROFILE_NAMES[@]} == 0 )); then
        say 'PipeWire exposes no available A2DP profiles for this device.' \
            'PipeWire не показывает доступных A2DP-профилей для этого устройства.'
        say 'Reconnect the headphones, then try again. Only codecs supported by both the audio stack and the headphones can appear here.' \
            'Переподключи наушники и повтори. Здесь могут появиться только кодеки, доступные в аудиосистеме и поддерживаемые наушниками.'
        pause_screen
        return
    fi

    active="$(get_active_profile "$SELECTED_CARD")"
    echo
    printf '%s: %s  [%s]\n' "$(msg 'Device' 'Устройство')" "$SELECTED_NAME" "$SELECTED_ADDRESS"
    say 'A2DP profiles/codecs exposed for this device:' 'Доступные для этого устройства A2DP-профили/кодеки:'
    for i in "${!PROFILE_NAMES[@]}"; do
        if [[ "${PROFILE_NAMES[$i]}" == "$active" ]]; then
            printf '  %d) %s — %s  [%s]\n' "$((i + 1))" "${PROFILE_LABELS[$i]}" "${PROFILE_NAMES[$i]}" "$(msg 'CURRENT' 'ТЕКУЩИЙ')"
        else
            printf '  %d) %s — %s\n' "$((i + 1))" "${PROFILE_LABELS[$i]}" "${PROFILE_NAMES[$i]}"
        fi
    done
    printf '  0) %s\n' "$(msg 'Back' 'Назад')"
    read -r -p "$(msg 'Choose A2DP profile/codec: ' 'Выбери A2DP-профиль/кодек: ')" choice || return
    [[ "$choice" =~ ^[0-9]+$ ]] || { say 'Invalid choice.' 'Неверный выбор.'; pause_screen; return; }
    (( choice == 0 )) && return
    (( choice >= 1 && choice <= ${#PROFILE_NAMES[@]} )) || { say 'Invalid choice.' 'Неверный выбор.'; pause_screen; return; }

    profile="${PROFILE_NAMES[$((choice - 1))]}"
    if pactl set-card-profile "$SELECTED_CARD" "$profile"; then
        printf '\n%s: %s\n' "$(msg 'Selected profile' 'Выбран профиль')" "$profile"
        say 'Done. If audio does not resume, select the Bluetooth headphones as output in KDE Audio settings.' \
            'Готово. Если звук не вернулся, выбери наушники устройством вывода в настройках звука KDE.'
        echo
        say 'Current codec details, if exposed by the audio server:' 'Текущие сведения о кодеке, если аудиосервер их показывает:'
        pactl list sinks 2>/dev/null | grep -i -E 'bluez5\.codec|api\.bluez5\.codec|a2dp_codec' || true
    else
        say 'Profile selection failed. The profile may have become unavailable; reconnect the headphones and retry.' \
            'Не удалось выбрать профиль. Возможно, он стал недоступен; переподключи наушники и повтори попытку.'
    fi
    pause_screen
}

restore_codecs() {
    remove_old_aac_override || return 1
    say 'The AAC-only override has been removed. The audio stack can expose all codecs available by default.' \
        'Ограничение только на AAC удалено. Теперь аудиосистема может показывать все кодеки, доступные по умолчанию.'
    say 'The exact list still depends on the installed PipeWire/WirePlumber build and the headphones.' \
        'Конкретный список всё равно зависит от установленной сборки PipeWire/WirePlumber и наушников.'
    pause_screen
}

reload_driver() {
    echo
    say 'Stopping Bluetooth...' 'Останавливаю Bluetooth...'
    sudo systemctl stop bluetooth || return 1

    say 'Reloading btusb...' 'Перезагружаю btusb...'
    if ! sudo modprobe -r btusb; then
        say 'Could not unload btusb. Bluetooth service will be restarted.' 'Не удалось выгрузить btusb. Служба Bluetooth будет запущена обратно.'
        sudo systemctl start bluetooth
        return 1
    fi

    if ! sudo modprobe btusb; then
        say 'Could not load btusb. Bluetooth service will be restarted.' 'Не удалось загрузить btusb. Служба Bluetooth будет запущена обратно.'
        sudo systemctl start bluetooth
        return 1
    fi

    sudo systemctl start bluetooth
    say 'Bluetooth driver reloaded.' 'Драйвер Bluetooth перезагружен.'
}

install_driver() {
    local m
    if [[ ! -f "$SRC/btusb.ko" ]]; then
        printf '%s\n' "$(msg 'Not found: ' 'Не найден файл: ')$SRC/btusb.ko"
        say 'Build the patched module first.' 'Сначала собери исправленный модуль.'
        pause_screen
        return 1
    fi
    for m in "${MODULES[@]}"; do
        if [[ ! -f "$SRC/$m.ko" ]]; then
            printf '%s\n' "$(msg 'Missing module: ' 'Не найден модуль: ')$SRC/$m.ko"
            pause_screen
            return 1
        fi
    done

    printf '%s\n' "$(msg 'Installing patched modules for kernel ' 'Устанавливаю исправленные модули для ядра ')$KVER..."
    sudo install -d "$DST" || return 1
    for m in "${MODULES[@]}"; do
        sudo install -m 644 "$SRC/$m.ko" "$DST/$m.ko" || return 1
    done
    sudo depmod -a "$KVER" || return 1
    say 'Modules installed.' 'Модули установлены.'
    reload_driver
    pause_screen
}

install_dependencies() {
    local packages=(bluez bluez-utils pipewire pipewire-audio pipewire-pulse wireplumber git base-devel)
    local missing=() pkg os_id="" kernel_pkg="" headers_pkg="" build_link="/usr/lib/modules/$KVER/build"

    if [[ -r /etc/os-release ]]; then
        . /etc/os-release
        os_id="${ID:-}"
    fi

    if [[ "$os_id" != "arch" ]] || ! command -v pacman >/dev/null 2>&1; then
        echo
        say 'Automatic installation is supported on Arch Linux only.' \
            'Автоматическая установка поддерживается только в Arch Linux.'
        say 'The required Arch package names are:' 'Необходимые пакеты (названия для Arch Linux):'
        printf '  - %s\n' "${packages[@]}"
        printf '  - %s\n' 'the headers package matching the running kernel (for example: linux-headers for the standard Arch kernel)'
        echo
        say 'Install equivalent packages manually with your distribution package manager.' \
            'Установи соответствующие пакеты вручную через менеджер пакетов своего дистрибутива.'
        pause_screen
        return 1
    fi

    # Find which installed Arch package owns the running kernel's module tree.
    kernel_pkg="$(pacman -Qqo "/usr/lib/modules/$KVER" 2>/dev/null | head -n 1 || true)"
    case "$kernel_pkg" in
        linux) headers_pkg="linux-headers" ;;
        linux-lts) headers_pkg="linux-lts-headers" ;;
        linux-zen) headers_pkg="linux-zen-headers" ;;
        linux-hardened) headers_pkg="linux-hardened-headers" ;;
        *) headers_pkg="" ;;
    esac
    if [[ -n "$headers_pkg" ]]; then packages+=("$headers_pkg"); fi

    for pkg in "${packages[@]}"; do
        pacman -Q "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
    done

    if (( ${#missing[@]} )); then
        printf '%s: %s\n' "$(msg 'Installing packages' 'Устанавливаю пакеты')" "${missing[*]}"
        say 'This installs missing packages only; it does not run a full system upgrade.' \
            'Устанавливаются только недостающие пакеты; полное обновление системы не запускается.'
        if ! sudo pacman -S --needed "${missing[@]}"; then
            say 'Package installation failed. Check the network and pacman output.' \
                'Установка пакетов не удалась. Проверь подключение и вывод pacman.'
            pause_screen
            return 1
        fi
    else
        say 'All listed Bluetooth/audio/build packages are already installed.' \
            'Все перечисленные пакеты Bluetooth, аудио и сборки уже установлены.'
    fi

    if command -v bluetoothctl >/dev/null 2>&1; then
        sudo systemctl enable --now bluetooth.service || \
            say 'Could not enable/start bluetooth.service automatically.' 'Не удалось автоматически включить/запустить bluetooth.service.'
    fi

    echo
    if [[ -e "$build_link" ]]; then
        printf '%s: %s\n' "$(msg 'Kernel build directory detected' 'Найден каталог сборки ядра')" "$build_link"
    else
        say 'No build directory exists for the running kernel. Install the matching kernel headers/source before building a module.' \
            'Для запущенного ядра не найден каталог сборки. Перед сборкой модуля установи подходящие заголовки/исходники ядра.'
    fi
    say 'This step does not yet download and patch the full kernel source automatically; driver building still needs a source tree matching the running kernel.' \
        'Этот шаг пока не скачивает и не исправляет полные исходники ядра автоматически; для сборки драйвера всё ещё нужны исходники, соответствующие запущенному ядру.'
    pause_screen
}


# Download the maintained multi-kernel DKMS implementation, unpack it, and
# let its installer build/install the module for the currently running kernel.
auto_download_build_install() {
    local os_id="" packages=(git dkms base-devel bc bluez bluez-utils)
    local missing=() kernel_pkg="" headers_pkg="" build_link="/usr/lib/modules/$KVER/build"
    local work_root="$HOME/.cache/bt-dongle-fix" repo="$HOME/.cache/bt-dongle-fix/csr8510-fix"

    if [[ -r /etc/os-release ]]; then
        . /etc/os-release
        os_id="${ID:-}"
    fi

    echo
    say 'Automatic source download and DKMS build' 'Автоматическое скачивание исходников и сборка через DKMS'
    printf '%s: %s\n' "$(msg 'Original kernel' 'Исходное ядро')" "$KVER"

    if [[ "$os_id" != "arch" ]] || ! command -v pacman >/dev/null 2>&1; then
        say 'This automatic dependency setup is supported on Arch Linux only. Required package names for Arch:' \
            'Автоматическая установка зависимостей поддерживается только в Arch Linux. Необходимые названия пакетов для Arch:'
        printf '  - %s\n' "${packages[@]}"
        printf '  - %s\n' 'the headers/development package matching the running kernel'
        say 'Install equivalent packages with your distribution package manager, then run this option again.' \
            'Установи соответствующие пакеты через менеджер своего дистрибутива и повтори этот пункт.'
        pause_screen
        return 1
    fi

    # Derive the header package from the package owning the running kernel.
    kernel_pkg="$(pacman -Qqo "/usr/lib/modules/$KVER/vmlinuz" 2>/dev/null | head -n 1 || true)"
    if [[ -z "$kernel_pkg" ]]; then
        kernel_pkg="$(pacman -Qqo "/usr/lib/modules/$KVER" 2>/dev/null | head -n 1 || true)"
    fi
    if [[ -n "$kernel_pkg" ]]; then
        headers_pkg="${kernel_pkg}-headers"
        packages+=("$headers_pkg")
    fi

    for pkg in "${packages[@]}"; do
        pacman -Q "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
    done
    if (( ${#missing[@]} )); then
        printf '%s: %s\n' "$(msg 'Installing missing packages' 'Устанавливаю недостающие пакеты')" "${missing[*]}"
        say 'Only listed packages are requested; no full system upgrade is started.' \
            'Запрашивается установка только перечисленных пакетов; полное обновление системы не запускается.'
        if ! sudo pacman -S --needed "${missing[@]}"; then
            say 'Package installation failed. Nothing was built or installed.' \
                'Не удалось установить пакеты. Сборка и установка драйвера не выполнялись.'
            pause_screen
            return 1
        fi
    fi

    if [[ ! -e "$build_link" ]]; then
        echo
        say 'No build directory exists for the running kernel.' 'Для запущенного ядра не найден каталог сборки.'
        printf '  %s\n' "$(msg 'Expected:' 'Ожидался путь:') $build_link"
        say 'Install the exact matching kernel headers/development package, or boot a kernel for which headers are available, then retry.' \
            'Установи точные заголовки/пакет разработки для этого ядра или загрузи ядро, для которого они доступны, затем повтори попытку.'
        pause_screen
        return 1
    fi

    mkdir -p "$work_root" || return 1
    if [[ -d "$repo/.git" ]]; then
        say 'Updating the existing source checkout...' 'Обновляю уже скачанные исходники...'
        if ! git -C "$repo" pull --ff-only; then
            say 'Could not update the source checkout.' 'Не удалось обновить исходники.'
            pause_screen
            return 1
        fi
    else
        rm -rf -- "$repo"
        say 'Downloading driver source and kernel-version variants from GitHub...' \
            'Скачиваю исходники драйвера и варианты для разных версий ядра с GitHub...'
        if ! git clone --depth 1 https://github.com/hhsnake/csr8510-fix.git "$repo"; then
            say 'Download failed. Check your internet connection and GitHub access.' \
                'Скачать не удалось. Проверь интернет-соединение и доступ к GitHub.'
            pause_screen
            return 1
        fi
    fi

    if [[ ! -x "$repo/install.sh" ]]; then
        say 'The downloaded repository does not contain an executable install.sh.' \
            'В скачанном репозитории нет исполняемого install.sh.'
        pause_screen
        return 1
    fi

    echo
    say 'Building and installing the DKMS module for the running kernel...' \
        'Собираю и устанавливаю модуль DKMS для запущенного ядра...'
    say 'The source project selects the nearest included kernel variant; custom or newer kernels may still fail to build.' \
        'Проект выбирает ближайший имеющийся вариант исходников; на кастомных или более новых ядрах сборка всё ещё может завершиться ошибкой.'
    if ! sudo bash "$repo/install.sh"; then
        say 'Build/install failed. The installer output above contains the reason; the current kernel was not confirmed fixed.' \
            'Сборка/установка не удалась. Причина указана выше; исправление для текущего ядра не подтверждено.'
        pause_screen
        return 1
    fi

    say 'Installer finished. DKMS should rebuild the module for future kernel updates when matching headers are installed.' \
        'Установщик завершил работу. DKMS должен пересобирать модуль после обновлений ядра при наличии соответствующих заголовков.'
    pause_screen
}

show_driver_path() {
    echo
    if ! modinfo -n btusb; then
        say 'Could not determine the btusb module path.' 'Не удалось определить путь модуля btusb.'
    fi
    pause_screen
}

while true; do
    echo
    echo '========================================'
    echo '         Bluetooth Dongle Fix'
    echo '         CSR8510 A10 Bluetooth Dongle'
    echo '         USB ID: 0a12:0001 | Device: BT DONGLE10'
    printf '         Original kernel: %s\n' "$KVER"
    if [[ -n "$SELECTED_NAME" ]]; then
        printf '         %s: %s [%s]\n' "$(msg 'Selected device' 'Выбрано устройство')" "$SELECTED_NAME" "$SELECTED_ADDRESS"
    fi
    echo '========================================'
    printf '1) %s\n' "$(msg 'Install / reinstall patched driver' 'Установить / переустановить исправленный драйвер')"
    printf '2) %s\n' "$(msg 'Reload installed Bluetooth driver' 'Перезагрузить установленный Bluetooth-драйвер')"
    printf '3) %s\n' "$(msg 'Show btusb module path' 'Показать путь модуля btusb')"
    printf '4) %s\n' "$(msg 'Choose Bluetooth device' 'Выбрать Bluetooth-устройство')"
    printf '5) %s\n' "$(msg 'Choose A2DP profile / codec for selected device' 'Выбрать A2DP-профиль / кодек для выбранного устройства')"
    printf '6) %s\n' "$(msg 'Use all codecs available by default' 'Использовать все кодеки, доступные по умолчанию')"
    printf '7) %s\n' "$(msg 'Download/install required packages (Arch only)' 'Скачать/установить пакеты (только Arch)')"
    printf '8) %s\n' "$(msg 'Download, unpack, build and install fix (DKMS)' 'Скачать, распаковать, собрать и установить исправление (DKMS)')"
    printf 'L) Language\n'
    printf '0) %s\n' "$(msg 'Exit' 'Выход')"
    echo
    read -r -p "$(msg 'Choice: ' 'Выбор: ')" choice || exit 0

    case "${choice,,}" in
        1) install_driver ;;
        2) reload_driver; pause_screen ;;
        3) show_driver_path ;;
        4) if choose_bt_card; then
               printf '\n%s: %s [%s]\n' "$(msg 'Selected device' 'Выбрано устройство')" "$SELECTED_NAME" "$SELECTED_ADDRESS"
               pause_screen
           fi ;;
        5) choose_a2dp_profile ;;
        6) restore_codecs ;;
        7) install_dependencies ;;
        8) auto_download_build_install ;;
        l|language) language_menu ;;
        0) exit 0 ;;
        *) say 'Invalid choice.' 'Неверный выбор.'; pause_screen ;;
    esac
done
