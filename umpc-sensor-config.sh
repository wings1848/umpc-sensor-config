#!/usr/bin/env bash
#
# UMPC 传感器配置脚本
# 支持 GPD Pocket 3 设备的屏幕自动旋转
#

set -o errexit
set -o nounset
set -o pipefail

#==============================================================================
# 常量定义
#==============================================================================

readonly UMPC="gpd-pocket3"
readonly HWDB_CONF="/etc/udev/hwdb.d/61-${UMPC}-sensor-local.hwdb"
readonly BACKUP_DIR="/var/backups/umpc-sensor-config"
readonly SCRIPT_NAME="$(basename "$0")"

# 日志级别: DEBUG, INFO, WARN, ERROR
LOG_LEVEL="${LOG_LEVEL:-INFO}"
DRY_RUN="${DRY_RUN:-false}"

#==============================================================================
# 日志函数
#==============================================================================

function log_debug() {
  if [[ "${LOG_LEVEL}" == "DEBUG" ]]; then
    echo "[DEBUG] $*" >&2
  fi
}

function log_info() {
  if [[ "${LOG_LEVEL}" != "ERROR" ]]; then
    echo "[INFO] $*"
  fi
}

function log_warn() {
  if [[ "${LOG_LEVEL}" != "ERROR" ]]; then
    echo "[WARN] $*" >&2
  fi
}

function log_error() {
  echo "[ERROR] $*" >&2
}

#==============================================================================
# 工具函数
#==============================================================================

function run_cmd() {
  if [[ "${DRY_RUN}" == "true" ]]; then
    log_info "[DRY-RUN] $*"
  else
    log_debug "执行: $*"
    "$@"
  fi
}

function check_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    log_error "必须以 root 身份运行 ${SCRIPT_NAME}"
    exit 1
  fi
}

function find_iio_device() {
  local device
  device=$(find /sys/bus/iio/devices -name "iio:device*" -type l 2>/dev/null | head -1)
  if [[ -n "${device}" ]]; then
    basename "${device}"
  fi
}

#==============================================================================
# 检测函数
#==============================================================================

function is_kde_desktop() {
  if [[ -n "${XDG_CURRENT_DESKTOP:-}" ]]; then
    case "${XDG_CURRENT_DESKTOP}" in
      *KDE*|*kde*|*Plasma*|*plasma*)
        return 0
        ;;
    esac
  fi
  
  if pgrep -x "plasmashell" > /dev/null 2>&1; then
    return 0
  fi
  
  return 1
}

function detect_package_manager() {
  local -a managers=("apt-get:apt" "dnf:dnf" "pacman:pacman" "zypper:zypper" "apk:apk" "yum:yum")
  
  for manager_def in "${managers[@]}"; do
    local cmd="${manager_def%%:*}"
    local name="${manager_def##*:}"
    if command -v "${cmd}" > /dev/null 2>&1; then
      echo "${name}"
      return 0
    fi
  done
  
  echo "unknown"
  return 1
}

#==============================================================================
# 安装函数
#==============================================================================

function get_install_command() {
  local pkg_manager="$1"
  shift
  local -a pkgs=("$@")
  
  case "${pkg_manager}" in
    apt)
      echo "apt-get update && apt-get install -y ${pkgs[*]}"
      ;;
    dnf|yum)
      echo "${pkg_manager} install -y ${pkgs[*]}"
      ;;
    pacman)
      echo "pacman -S --noconfirm ${pkgs[*]}"
      ;;
      zypper)
      echo "zypper install -y ${pkgs[*]}"
      ;;
    apk)
      echo "apk add ${pkgs[*]}"
      ;;
    *)
      log_error "不支持的包管理器: ${pkg_manager}"
      return 1
      ;;
  esac
}

function install_required_packages() {
  local pkg_manager
  pkg_manager="$(detect_package_manager)"
  
  if [[ "${pkg_manager}" == "unknown" ]]; then
    log_warn "无法识别的包管理器，请手动安装 iio-sensor-proxy"
    is_kde_desktop && log_warn "KDE 桌面环境还需要安装 kscreen"
    return 1
  fi
  
  log_info "检测到 ${pkg_manager} 包管理器"
  
  local -a base_pkgs=("iio-sensor-proxy")
  local -a kde_pkgs=("kscreen")
  local -a pkgs=("${base_pkgs[@]}")
  
  if is_kde_desktop; then
    log_info "检测到 KDE 桌面环境"
    pkgs+=("${kde_pkgs[@]}")
  fi
  
  log_info "正在安装: ${pkgs[*]}"
  
  local install_cmd
  install_cmd="$(get_install_command "${pkg_manager}" "${pkgs[@]}")"
  
  if [[ "${DRY_RUN}" == "true" ]]; then
    log_info "[DRY-RUN] 将执行: ${install_cmd}"
  else
    if ! eval "${install_cmd}"; then
      log_error "软件包安装失败"
      return 1
    fi
  fi
}

#==============================================================================
# 配置管理函数
#==============================================================================

function backup_existing_config() {
  if [[ -f "${HWDB_CONF}" ]]; then
    log_info "备份现有配置..."
    run_cmd mkdir -p "${BACKUP_DIR}"
    local backup_file="${BACKUP_DIR}/$(basename "${HWDB_CONF}").$(date +%Y%m%d_%H%M%S)"
    run_cmd cp "${HWDB_CONF}" "${backup_file}"
    log_info "已备份到: ${backup_file}"
  fi
}

function inject_data() {
  local target_file="$1"
  local source_file="data/$(basename "${target_file}")"
  local target_dir
  target_dir="$(dirname "${target_file}")"
  
  if [[ ! -f "${source_file}" ]]; then
    log_error "源文件不存在: ${source_file}"
    return 1
  fi
  
  log_info "注入配置: ${target_file}"
  
  if [[ ! -d "${target_dir}" ]]; then
    run_cmd mkdir -p "${target_dir}"
  fi
  
  run_cmd cp "${source_file}" "${target_file}"
}

function remove_config() {
  if [[ -f "${HWDB_CONF}" ]]; then
    log_info "移除配置文件: ${HWDB_CONF}"
    run_cmd rm -f "${HWDB_CONF}"
  else
    log_info "配置文件不存在，无需移除"
  fi
}

#==============================================================================
# 服务管理函数
#==============================================================================

function update_hwdb() {
  log_info "更新硬件数据库..."
  run_cmd systemd-hwdb update
}

function trigger_udev() {
  local iio_device
  iio_device="$(find_iio_device)"
  
  if [[ -n "${iio_device}" ]]; then
    log_info "触发 udev 规则: /dev/${iio_device}"
    run_cmd udevadm trigger -v -p "DEVNAME=/dev/${iio_device}"
  else
    log_warn "未找到 IIO 设备，跳过 udev 触发"
  fi
}

function manage_service() {
  local action="$1"
  
  case "${action}" in
    enable)
      log_info "启用并启动 iio-sensor-proxy 服务..."
      run_cmd systemctl enable --now iio-sensor-proxy.service
      run_cmd systemctl restart iio-sensor-proxy.service
      ;;
    disable)
      log_info "停止并禁用 iio-sensor-proxy 服务..."
      run_cmd systemctl stop iio-sensor-proxy.service 2>/dev/null || true
      run_cmd systemctl disable iio-sensor-proxy.service 2>/dev/null || true
      ;;
    status)
      systemctl status iio-sensor-proxy.service --no-pager 2>/dev/null || true
      ;;
  esac
}

#==============================================================================
# 主操作函数
#==============================================================================

function enable_sensor_config() {
  log_info "正在配置传感器..."
  
  if ! install_required_packages; then
    log_warn "软件包安装可能未完全成功，继续配置..."
  fi
  
  backup_existing_config
  inject_data "${HWDB_CONF}"
  update_hwdb
  trigger_udev
  manage_service "enable"
  
  log_info "传感器配置已应用"
  log_info "提示: 使用 'monitor-sensor' 命令测试传感器"
}

function disable_sensor_config() {
  log_info "正在移除传感器配置..."
  
  manage_service "disable"
  remove_config
  update_hwdb
  trigger_udev
  
  log_info "传感器配置已移除"
}

function check_status() {
  log_info "检查传感器配置状态..."
  
  echo ""
  echo "=== 配置文件 ==="
  if [[ -f "${HWDB_CONF}" ]]; then
    echo "状态: 已配置"
    echo "路径: ${HWDB_CONF}"
  else
    echo "状态: 未配置"
  fi
  
  echo ""
  echo "=== 服务状态 ==="
  manage_service "status"
  
  echo ""
  echo "=== IIO 设备 ==="
  local iio_device
  iio_device="$(find_iio_device)"
  if [[ -n "${iio_device}" ]]; then
    echo "设备: ${iio_device}"
    ls -la "/dev/${iio_device}" 2>/dev/null || echo "设备节点未创建"
  else
    echo "未找到 IIO 设备"
  fi
  
  echo ""
  echo "=== 桌面环境 ==="
  if is_kde_desktop; then
    echo "类型: KDE/Plasma"
  else
    echo "类型: 其他 (${XDG_CURRENT_DESKTOP:-unknown})"
  fi
}

#==============================================================================
# 帮助和使用说明
#==============================================================================

function usage() {
  cat << EOF

使用方法: ${SCRIPT_NAME} [选项] <命令>

命令:
  enable   - 应用传感器配置
  disable  - 移除传感器配置
  status   - 检查当前状态
  help     - 显示此帮助

选项:
  --dry-run    - 模拟运行，不执行实际修改
  --debug      - 启用调试日志
  -h, --help   - 显示帮助信息

环境变量:
  LOG_LEVEL    - 日志级别: DEBUG, INFO, WARN, ERROR (默认: INFO)
  DRY_RUN      - 模拟模式: true/false (默认: false)

示例:
  sudo ${SCRIPT_NAME} enable
  sudo ${SCRIPT_NAME} --dry-run enable
  LOG_LEVEL=DEBUG sudo ${SCRIPT_NAME} enable

EOF
  exit 0
}

#==============================================================================
# 参数解析
#==============================================================================

function parse_args() {
  local -a args=()
  
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run)
        DRY_RUN="true"
        shift
        ;;
      --debug)
        LOG_LEVEL="DEBUG"
        shift
        ;;
      -h|--help)
        usage
        ;;
      -*)
        log_error "未知选项: $1"
        usage
        ;;
      *)
        args+=("$1")
        shift
        ;;
    esac
  done
  
  if [[ ${#args[@]} -eq 0 ]]; then
    log_error "未指定命令"
    usage
  fi
  
  echo "${args[0]}"
}

#==============================================================================
# 主函数
#==============================================================================

function main() {
  check_root
  
  local mode
  mode="$(parse_args "$@")"
  mode="$(echo "${mode}" | tr '[:upper:]' '[:lower:]')"
  
  log_debug "运行模式: ${mode}"
  log_debug "模拟模式: ${DRY_RUN}"
  log_debug "日志级别: ${LOG_LEVEL}"
  
  case "${mode}" in
    -e|--enable|enable)
      enable_sensor_config
      ;;
    -d|--disable|disable)
      disable_sensor_config
      ;;
    status)
      check_status
      ;;
    -h|--h|-help|--help|help)
      usage
      ;;
    *)
      log_error "不支持的操作: ${mode}"
      usage
      ;;
  esac
}

#==============================================================================
# 脚本入口
#==============================================================================

main "$@"
