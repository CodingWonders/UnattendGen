![Banner](./res/banner.png)
[![](https://dcbadge.limes.pink/api/server/https://discord.gg/hJJTrMNP5p?theme=default-inverted&style=for-the-badge)](https://discord.gg/5TxEmKXNwu)

**UnattendGen** is a console application that generates unattended answer files given certain parameters.

## Licenses

- **Program:** GNU GPLv3
- **Library:** MIT

This project uses Christoph Schneegans' unattended answer file generation library for core functionality. Its license file, including its source files, can be found in the `Library` folder.

## Compatibility

UnattendGen is compatible with the following operating systems:

- **Windows**: Windows 7/Server 2008 R2 (SP1) and later
- **Linux**: Any distribution with .NET 9 support
- **macOS**: Any version with .NET 9 support

![Server 2008 R2](./res/win2008r2_compat.png)

## Usage

When running the program with the `/?` argument, you will see the following usage pattern:

```
UnattendGen [--target=<targetPath>] [--regionfile=<regionFile>] [--architecture={ x86 ; i386 | x64 ; amd64 | aarch64 ; arm64 }[,...]] [--LabConfig] [--BypassNRO] [--computername=<compName>] [--tzImplicit] [--partmode={ interactive | unattended }] [--firmware | --generic | --customkey=<key>] [--msa] [--customusers] [--autologon={ firstadmin | builtinadmin }] [--b64obscure] [--pwExpire=<days>] [--lockout={ yes | no } [--vm={ vbox_gas | vmware | virtio | parallels }] [--wifi={ yes | no }] [--telem={ yes | no }] [--customscripts] [--restartexplorer] [--customcomponents]
```

When running the program with no arguments, it will generate a basic answer file with default settings. If you want to avoid this behavior and create your custom answer file, you will need to pass the appropriate switches.

### Switches

**General switches**

| Switch | Action |
|:--:|:--|
| `--target` | Saves the answer file to the path defined in `<targetPath>`. If this switch is not passed, UnattendGen will save the answer file to `unattend.xml` in the program directory |

**Regional settings**

| Switch | Action |
|:--:|:--|
| `--regionfile` | Configures regional settings based on the XML configuration file that you will need to create manually. Read the Configuration Files section for more information. If this switch is not passed, UnattendGen will use interactive settings (which will make Setup ask you) |

**Basic system settings**

| Switch | Action |
|:--:|:--|
| `--architecture` | Configures the system architecture to use with the unattended answer file. You can choose either of the following options: `x86` or `i386` for 32-bit systems (use therefore with Windows 10), `x64` or `amd64` for 64-bit systems; or `aarch64` or `arm64` for ARM-based chips (usually found in single-board computers (SBCs)) (use with Windows on ARM only). If this switch is not passed, UnattendGen will default to `amd64`. If you want to configure multiple architectures for your answer file, separate them with commas |
| `--LabConfig` | Configures registry keys that enable you to bypass the system requirement checks for Windows 11 Setup. If this switch is not passed, these settings are not configured. Otherwise, the target file must be used only on Windows 11 |
| `--BypassNRO` | Configures registry keys that enable you to bypass the mandatory network connection setup of the Out-of-box Experience (OOBE) for Windows 11. If this switch is not passed, these settings are not configured. Otherwise, the target file must be used only on Windows 11. Also note that this may not work on version 24H2 |
| `--computername` | Configures the name of the computer using the value defined in `<compName>`. If this switch is not passed, a random computer name will be chosen |

**Time zone settings**

| Switch | Action |
|:--:|:--|
| `--tzImplicit` | Configures the system to determine the time zone from the regional settings chosen with `--regionfile`. If this switch is not passed, UnattendGen will configure the time zone based on your configuration |

**Disk configuration settings**

| Switch | Action |
|:--:|:--|
| `--partmode` | Sets the disk configuration mode. You can choose either of the following options: `interactive` (Setup will ask you), `unattended` (configures options for Disk 0 based on a configuration file). If this switch is not passed, UnattendGen will use interactive settings |

**Edition settings**

> [!NOTE]
> Don't use all switches as one will take more precedence than the other

| Switch | Action |
|:--:|:--|
| `--firmware` | The target system will use the product key embedded in the computer's firmware |
| `--generic` | Configures the edition of the installation based on a configuration file. If this switch is not passed, UnattendGen will use a generic Pro edition |
| `--customkey` | Configures the edition of the installation based on a product key defined in `<key>`. **Make sure your product key is valid before passing it** |

**User settings**

> [!NOTE]
> If you don't specify `--customusers`, you will not be able to use `--autologon` and/or `--b64obscure`

| Switch | Action |
|:--:|:--|
| `--msa` | Configures the target system to ask for a Microsoft account |
| `--customusers` | Configures user accounts based on a configuration file. If this switch is not specified, UnattendGen will use interactive settings |
| `--autologon` | Configures autologon settings. You can use either of the following options: `firstadmin` (Setup will use the first administrator account in the user configuration file), or `builtinadmin` (Setup will use the built-in Administrator account with the password defined in a configuration file). This switch requires `--customusers`, and, if not set, UnattendGen will disable autologon |
| `--b64obscure` | Configures user passwords to be obscured with Base64. This switch requires `--customusers` |
| `--pwExpire` | Configures user passwords to be expired after an amount of days defined in `<days>` (this is not recommended by NIST) |
| `--lockout` | Configures Account Lockout settings for users. You can specify either `yes` (to configure these settings with a configuration file) or `no` (to disable Lockout policies - not recommended). If this switch is not passed, UnattendGen will use default policies |

**Virtual Machine support**

| Switch | Action |
|:--:|:--|
| `--vm` | Configures Virtual Machine support based on a provider. You can use either of the following options: `vbox_gas` (use with VirtualBox), `vmware` (use with VMware hypervisors); or `virtio` (use with QEMU-based hypervisors), `parallels` (use with Parallels hypervisors). If this switch is not specified, UnattendGen will disable enhanced support from your VM provider |

**Wireless settings**

| Switch | Action |
|:--:|:--|
| `--wifi` | Configures wireless network settings. You can specify either `yes` (to configure these settings with a configuration file) or `no` (to skip this configuration). If this switch is not specified, UnattendGen will use interactive settings |

**System telemetry**

| Switch | Action |
|:--:|:--|
| `--telem` | Configures system telemetry settings. You can specify either `yes` (to enable telemetry) or `no` (to (attempt to) disable telemetry). If this switch is not specified, UnattendGen will use interactive settings |

**Post-installation scripts**

| Switch | Action |
|:--:|:--|
| `--customscripts` | Configures custom scripts given a `scripts.xml` file |
| `--restartexplorer` | Configures the system to restart Windows Explorer after all scripts are complete |

**Component configuration**

| Switch | Action |
|:--:|:--|
| `--customcomponents` | Configures custom components using a configuration file. If this switch is not specified, UnattendGen will use default configurations and passes |

### Command-line wizard

To make using UnattendGen on the command-line easier, leverage the CLI version, available for all platforms.

**Requirements:** [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell), or Windows PowerShell 5.1 on Windows

```
pwsh ./cli/UnattendGenCLI.ps1
```

| Parameter | Action |
|:--:|:--|
| `-Target` | Path of the answer file. If this parameter is not passed, the wizard will ask for it |
| `-Generator` | Path of the UnattendGen program, or of its folder. If this parameter is not passed, the wizard will look for it next to the `cli` folder, in the build folders of the project, in the PATH and, on Windows, in DISMTools |

Press ENTER to accept the value in brackets. Type `:back` to return to the previous page, or `:quit` to leave. Before the answer file is created, you can review your settings and change any page.

On Windows, the wizard can also:

- Show lists and files in windows. Type `?` when you are asked for them
- Use the regional settings, time zone, name and edition of your computer
- Suggest the DNS and domain settings of your network when you join a domain
- Add the starter scripts of DISMTools
- Open the answer file in File Explorer, Notepad or Windows System Image Manager

> [!NOTE]
> If you configure disk 0 automatically, UnattendGen does not use the product key, the bypass of the system requirements, or the configuration set. The wizard does not ask for a product key in that case.

### Graphical User Interfaces

Currently, the only graphical user interface for UnattendGen is built into DISMTools. However, future plans include a cross-platform GUI for Linux and macOS. If you want to help me make it happen, feel free to contribute to this repository.

### Configuration files

You can look at example configuration files with the following links:

- [Regional configuration](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/regionTest.xml)
- [Disk 0 Settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/unattPartSettings.xml)
- [DiskPart settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/diskPartSettings.xml)
- [Generic edition settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/edition.xml)
- [User accounts](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/userAccounts.xml)
- [Built-in Admin autologon settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/autoLogon.xml)
- [Lockout settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/lockout.xml)
- [Wireless settings](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/wireless.xml)
- [Post-installation scripts](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/scripts.xml)
- [Custom components](https://github.com/CodingWonders/UnattendGen/blob/master/Tests/Components)


## Building

**Requirements:** [.NET 10 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/10.0), Visual Studio 2026

### Initializing submodules

This repository uses submodules, which you can initialize by running the following commands:

- `git submodule init` (clones all submodules)
- `git submodule update` (updates the submodules to their latest commits)

- You can also clone the repository while passing the `--recurse-submodules` flag for a simple one-liner!

Learn more [here](https://git-scm.com/book/en/v2/Git-Tools-Submodules)

### Building the project

1. Open the project
2. Click Build -> Build solution, or press CTRL+SHIFT+B

## Contributing

1. Fork this repository
2. Work on your changes **AND TEST THEM**
3. Commit the changes and push them
4. Make a pull request
