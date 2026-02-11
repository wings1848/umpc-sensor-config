# Agent Guidelines for UMPC Sensor Config Project

This repository contains a Bash script for configuring sensors on GPD Pocket 3 UMPC devices.

## Project Overview

- **Language**: Bash/shell scripting
- **Main Script**: `umpc-sensor-config.sh` (~446 lines)
- **Purpose**: Configure screen auto-rotation via iio-sensor-proxy on GPD Pocket 3
- **Target**: Linux systems with systemd

## Build/Lint/Test Commands

### Linting (Run before committing)

```bash
# Check script for common errors and style issues (MUST RUN before committing)
shellcheck umpc-sensor-config.sh

# Check syntax without executing (MUST RUN before committing)
bash -n umpc-sensor-config.sh

# Verify all scripts in the project
shellcheck **/*.sh
```

### Testing

```bash
# Run all tests (requires bats-core to be installed)
bats tests/

# Run a single test file
bats tests/test_installation.bats

# Run a specific test by name
bats --filter "test enable command" tests/

# Run tests with verbose output
bats --verbose-run tests/

# Run tests in TAP format
bats --tap tests/
```

#### Creating Tests
- Use `bats-core` for testing (install via package manager: `apt install bats` or similar)
- Place test files in `tests/` directory as `test_*.bats` or `*_test.bats`
- Use `@test` annotations for test cases
- Note: The `tests/` directory does not exist yet - create it when adding tests

Example:
```bash
#!/usr/bin/env bats

@test "script syntax is valid" {
  bash -n umpc-sensor-config.sh
}

@test "script passes shellcheck" {
  shellcheck umpc-sensor-config.sh
}
```

## Code Style Guidelines

### Bash/Shell Script Standards

#### Shebang and Strict Mode
Always use at the top of scripts:
```bash
#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail
```

#### Function Naming
- Use `snake_case` for function names: `enable_sensor_config()`
- Prefix private/internal functions with underscore: `_helper_function()`
- Use descriptive, action-oriented names: `detect_package_manager()`, `backup_existing_config()`

#### Variable Naming
- Use `UPPER_CASE` for constants and environment variables
- Use `snake_case` for local variables
- Use `readonly` for constants: `readonly SCRIPT_NAME="$(basename "$0")"`
- Declare local variables: `local var_name="value"`

#### Error Handling
- Always check command exit codes
- Use `|| true` when a failure is acceptable
- Provide meaningful error messages with `log_error()`
- Exit with appropriate codes (0 for success, 1 for errors)

#### Logging
Use the built-in logging functions:
- `log_debug()` - Detailed debugging info
- `log_info()` - General information (default level)
- `log_warn()` - Warning messages
- `log_error()` - Error messages (always shown)

Control verbosity via `LOG_LEVEL` environment variable.

#### Quoting and Expansion
- Always quote variables: `"${var}"` not `$var`
- Use `${var}` braces for clarity
- Use `[[ ]]` for tests instead of `[ ]`
- Quote command substitutions: `"$(command)"`

#### Comments and Documentation
- Use Chinese (中文) for user-facing messages and output
- Use English for code comments and internal documentation
- Add comments for complex logic or non-obvious behavior
- Group related functions with section headers

## Project Structure

```
/home/wings/Project/umpc/
├── umpc-sensor-config.sh          # Main configuration script
├── data/                          # Configuration data files
│   └── 61-gpd-pocket3-sensor-local.hwdb
├── tests/                         # Test files (bats-core) - TO BE CREATED
├── README.md                      # Project documentation
├── LICENSE                        # MIT License
└── AGENTS.md                      # This file
```

## Dependencies

### Runtime Dependencies
- `systemd` (systemctl, systemd-hwdb)
- `udevadm`
- Package manager: apt, dnf, yum, pacman, zypper, or apk
- `iio-sensor-proxy` service

### Development Dependencies
- `shellcheck` - Static analysis for shell scripts
- `bats-core` - Testing framework for Bash

## Pre-commit Checklist

Before creating a commit, agents MUST:
1. Run `bash -n umpc-sensor-config.sh` to check syntax
2. Run `shellcheck umpc-sensor-config.sh` to check for issues
3. If tests exist, run `bats tests/` to ensure they pass
4. Verify user-facing messages are in Chinese
5. Ensure code comments are in English

## Important Notes

1. **Root Required**: Script must run as root (uses `check_root()` function)
2. **Dry Run Mode**: Use `--dry-run` flag to preview changes without applying them
3. **Backup**: Config files are backed up to `/var/backups/umpc-sensor-config/`
4. **Desktop Detection**: Automatically detects KDE/Plasma for additional packages
5. **Package Managers**: Supports apt, dnf, yum, pacman, zypper, and apk

## Common Tasks

**Adding New Device Support:**
1. Create hwdb file in `data/` directory
2. Update constants in script (UMPC variable)
3. Test with `--dry-run` first

**Adding New Package Manager:**
1. Add to `managers` array in `detect_package_manager()`
2. Add case in `get_install_command()`

### Debugging
```bash
# Enable debug logging
LOG_LEVEL=DEBUG sudo ./umpc-sensor-config.sh enable

# Dry run to see what would happen
sudo ./umpc-sensor-config.sh --dry-run enable

# Check script syntax only
bash -n umpc-sensor-config.sh

# Run shellcheck
shellcheck umpc-sensor-config.sh
```
