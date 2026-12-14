#!/usr/bin/env bash
#
# fedora-setup.sh: встановлення утиліт і застосунків для Fedora Workstation
# Використання:
#   ./fedora-setup.sh              # усе
#   ./fedora-setup.sh --cli-only   # тільки утиліти командного рядка
#   ./fedora-setup.sh --gui-only   # тільки графічні застосунки
#   ./fedora-setup.sh --dry-run    # показати, що буде зроблено, без змін
#
set -uo pipefail

MODE="all"
DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    --cli-only) MODE="cli" ;;
    --gui-only) MODE="gui" ;;
    --dry-run)  DRY_RUN=1 ;;
    -h|--help)  sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Невідомий параметр: $arg"; exit 1 ;;
  esac
done

if [[ $EUID -eq 0 ]]; then
  echo "Не запускайте скрипт від root. sudo буде викликано автоматично."
  exit 1
fi

LOG_FILE="$HOME/fedora-setup-$(date +%Y%m%d-%H%M%S).log"
FAILED=()

log()  { echo -e "\e[1;32m[+]\e[0m $*" | tee -a "$LOG_FILE"; }
info() { echo -e "\e[1;34m[i]\e[0m $*" | tee -a "$LOG_FILE"; }
warn() { echo -e "\e[1;33m[!]\e[0m $*" | tee -a "$LOG_FILE"; FAILED+=("$*"); }

run() {
  if (( DRY_RUN )); then
    echo "    [dry-run] $*" | tee -a "$LOG_FILE"
    return 0
  fi
  "$@" 2>&1 | tee -a "$LOG_FILE"
  return "${PIPESTATUS[0]}"
}

# ---------------------------------------------------------------------------
# Список пакетів
# ---------------------------------------------------------------------------

# RPM: утиліти командного рядка та системні інструменти
CLI_RPMS=(
  # Системне адміністрування та моніторинг
  htop btop ncdu tmux mtr nmap rsync smartmontools lm_sensors
  cockpit                     # веб-консоль керування системою (порт 9090)
  # Віртуалізація та контейнери
  podman distrobox moby-engine docker-cli
  # Шари сумісності та Windows
  wine winetricks waydroid
  # Синхронізація хмар
  rclone
)

# RPM: графічні застосунки з репозиторіїв Fedora та RPM Fusion
GUI_RPMS=(
  dnfdragora filelight          # керування пакетами та аналіз диска
  darktable inkscape            # графіка
  libreoffice                   # офіс
  scrcpy                        # Android на ПК
  wireshark                     # аналіз мережевого трафіку
  steam                         # RPM Fusion nonfree
  lutris
)

# Flatpak: застосунки з Flathub (ID перевірено за моїми знаннями, див. примітки)
FLATPAKS=(
  # Утиліти системи
  it.mijorus.gearlever          # Gear Level, AppImage
  com.github.tchx84.Flatseal    # дозволи Flatpak
  io.github.flattool.Warehouse  # керування Flatpak
  io.github.giantpinkrobots.flatsweep  # очистка Flatpak
  # Windows та інші платформи
  com.usebottles.bottles        # Bottles
  com.vysp3r.ProtonPlus         # ProtonPlus (Proton-GE ставиться з його інтерфейсу)
  net.codelogistics.webapphub   # Web App Hub
  io.podman_desktop.PodmanDesktop  # Podman Desktop
  # Комунікація
  com.discordapp.Discord
  org.telegram.desktop
  org.signal.Signal
  im.riot.Riot                  # Element
  com.rtosta.zapzap             # ZapZap (WhatsApp)
  # Музика
  com.spotify.Client
  io.github.seadve.Mousai
  com.rafaelmardojai.Blanket
  # Відео та запис
  com.obsproject.Studio
  com.dec05eba.gpu_screen_recorder
  # Медіа та графіка
  org.videolan.VLC
  com.github.unrud.VideoDownloader
  org.kde.kdenlive
  # Офіс та продуктивність
  md.obsidian.Obsidian
  org.mozilla.Thunderbird
  io.github.alainm23.planify
  com.rustdesk.RustDesk
  com.anydesk.Anydesk
  com.parsecgaming.parsec
  io.github.dialect_app.Dialect
  # Ігри
  com.heroicgameslauncher.hgl   # Heroic (Epic, GOG, Amazon)
  io.github.benjamimgois.goverlay
  org.prismlauncher.PrismLauncher  # альтернатива офіційному Minecraft Launcher
)

# Пакети, які треба шукати у Flathub вручну (ID не впевнений)
SEARCH_ONLY=(
  "Defuse" "Drift" "Focus Timer" "AudioTube" "XL Converter"
  "Deskflow" "Fluxer" "Kontainer" "WineGUI" "Viber"
)

# RPM, які не в репозиторіях Fedora, беремо з GitHub: "власник/репозиторій|назва"
GITHUB_RPMS=(
  "TibixDev/winboat|WinBoat"
  "storytold/craft-launcher|ArtCraft Launcher"
  "darlinghq/darling|Darling"
)

# Пряме посилання на rpm
URL_RPMS=(
  "https://download.nextcloud.com/office/desktopeditors/Nextcloud-Office-DesktopEditors-latest-linux-x64.rpm|Nextcloud Office"
)

# Вручну (немає rpm/flatpak або потрібна окрема інсталяція)
MANUAL=(
  "Viber: офіційного Flatpak немає, завантажити з viber.com"
  "Epic Games Launcher: використайте Heroic (встановлюється вище)"
  "Minecraft Launcher (офіційний): немає у Flathub, завантажити з minecraft.net"
  "SKlauncher: завантажити rpm/AppImage з sklauncher.org або GitHub"
  "Recomp Launcher: https://github.com/elripalda/RecompLauncher/releases"
  "Rclone Manager: завантажити з GitHub-релізів, якщо немає у репозиторіях"
  "Proton-GE: встановлюється через ProtonPlus (вкладка Proton-GE)"
  "Fluxer, Defuse, Drift, Focus Timer, AudioTube, XL Converter, Kontainer, WineGUI, Deskflow: див. пошук нижче"
)

# ---------------------------------------------------------------------------
# Функції встановлення
# ---------------------------------------------------------------------------

setup_repos() {
  log "Перевіряю репозиторії..."
  local fv
  fv=$(rpm -E %fedora)

  if ! rpm -q rpmfusion-free-release &>/dev/null; then
    run sudo dnf install -y \
      "https://mirrors.rpmfusion.org/free/fedora/rpm-fusion-free-release-${fv}.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpm-fusion-nonfree-release-${fv}.noarch.rpm" \
      || warn "RPM Fusion не встановлено (потрібен для Steam)"
  else
    info "RPM Fusion вже підключено"
  fi

  if ! flatpak remote-list | grep -q "^flathub"; then
    run flatpak remote-add --if-not-exists flathub \
      https://dl.flathub.org/repo/flathub.flatpakrepo \
      || warn "Не вдалося додати Flathub"
  else
    info "Flathub вже підключено"
  fi
}

install_rpms() {
  local label="$1"; shift
  local pkgs=("$@")
  log "DNF ($label): ${#pkgs[@]} пакетів"
  run sudo dnf install -y --skip-unavailable "${pkgs[@]}" \
    || warn "DNF ($label): деякі пакети не встановились"
}

install_flatpaks() {
  log "Flatpak: $# застосунків"
  local id
  for id in "$@"; do
    if flatpak info "$id" &>/dev/null; then
      info "вже встановлено: $id"
      continue
    fi
    run flatpak install -y --noninteractive flathub "$id" \
      || warn "Flatpak: $id"
  done
}

install_github_rpm() {
  local repo="$1" name="$2" url tmp
  log "GitHub: $name ($repo)"
  url=$(curl -fsSL "https://api.github.com/repos/${repo}/releases/latest" 2>/dev/null \
        | grep -o '"browser_download_url": *"[^"]*\.rpm"' \
        | head -n1 | cut -d'"' -f4)

  if [[ -z "$url" ]]; then
    warn "$name: rpm у останньому релізі не знайдено. Завантажте вручну: https://github.com/${repo}/releases"
    return
  fi

  if (( DRY_RUN )); then
    info "[dry-run] $url"
    return
  fi

  tmp=$(mktemp --suffix=.rpm)
  if curl -fL "$url" -o "$tmp" && run sudo dnf install -y "$tmp"; then
    :
  else
    warn "$name: помилка встановлення"
  fi
  rm -f "$tmp"
}

install_url_rpm() {
  local url="$1" name="$2"
  log "Пряме посилання: $name"
  run sudo dnf install -y "$url" || warn "$name: помилка встановлення"
}

search_hints() {
  log "Пошук у Flathub для застосунків, ID яких треба перевірити:"
  local q
  for q in "${SEARCH_ONLY[@]}"; do
    info "--- $q ---"
    flatpak search --columns=name,application "$q" 2>/dev/null | head -n 3 | tee -a "$LOG_FILE"
  done
}

post_install() {
  log "Фінальні налаштування..."

  # Docker: увімкнути сервіс (додавання в групу docker дає права root, тому робимо вручну)
  if command -v docker &>/dev/null; then
    run sudo systemctl enable --now docker || warn "Не вдалося запустити docker"
    info "Щоб працювати з docker без sudo: sudo usermod -aG docker \$USER (потім перелогіньтесь)"
  fi

  # Cockpit
  if rpm -q cockpit &>/dev/null; then
    run sudo systemctl enable --now cockpit.socket || warn "Не вдалося увімкнути cockpit"
    info "Cockpit доступний: https://localhost:9090"
  fi

  # Waydroid: ініціалізація (потрібне завантаження образу Android)
  if command -v waydroid &>/dev/null; then
    read -rp "Ініціалізувати Waydroid (завантажить образ Android, ~1 ГБ)? [y/N] " ans
    if [[ "${ans,,}" == "y" ]]; then
      run sudo waydroid init || warn "waydroid init"
    fi
  fi
}

print_summary() {
  echo
  log "Готово. Лог збережено: $LOG_FILE"
  if (( ${#FAILED[@]} > 0 )); then
    warn "Не вдалося встановити або знайти:"
    printf '    - %s\n' "${FAILED[@]}" | tee -a "$LOG_FILE"
  else
    log "Усе встановлено без помилок."
  fi
  echo
  info "Потребує ручного встановлення:"
  printf '    - %s\n' "${MANUAL[@]}" | tee -a "$LOG_FILE"
}

# ---------------------------------------------------------------------------
# Основний процес
# ---------------------------------------------------------------------------

main() {
  info "Режим: $MODE | dry-run: $DRY_RUN"
  setup_repos

  if [[ "$MODE" != "gui" ]]; then
    install_rpms "CLI" "${CLI_RPMS[@]}"
  fi

  if [[ "$MODE" != "cli" ]]; then
    install_rpms "GUI" "${GUI_RPMS[@]}"
    install_flatpaks "${FLATPAKS[@]}"

    for entry in "${GITHUB_RPMS[@]}"; do
      install_github_rpm "${entry%%|*}" "${entry##*|}"
    done
    for entry in "${URL_RPMS[@]}"; do
      install_url_rpm "${entry%%|*}" "${entry##*|}"
    done

    search_hints
  fi

  post_install
  print_summary
}

main
