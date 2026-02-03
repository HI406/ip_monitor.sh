# IP 监控脚本

本脚本用于在 Debian arm64 服务器上监控公网 IP 地址变更，包括 IPv4、IPv6 地址以及网络 NAT 类型的检测。

## 功能特性

- 每隔 10 分钟自动检测公网 IP 地址（IPv4 和 IPv6）
- 检测网络访问优先级（IPv4 或 IPv6）
- 使用小米 stun.miwifi.com 服务器检测 NAT 类型
- 当 IP 地址或 NAT 类型变更时，自动记录到日志文件
- 支持启动、停止、查看状态和测试功能

## 安装要求

### 基本依赖
- bash
- curl
- hostname

### 推荐依赖（用于更准确的 NAT 类型检测）
```bash
# 安装 stun-client 工具
sudo apt update && sudo apt install stun-client
```

## 使用方法

### 1. 给脚本添加执行权限
```bash
chmod +x ip_monitor.sh
```

### 2. 启动监控服务
```bash
# 启动监控服务（后台运行）
./ip_monitor.sh start

# 查看服务状态
./ip_monitor.sh status

# 停止服务
./ip_monitor.sh stop

# 测试功能（执行一次查询并显示结果）
./ip_monitor.sh test
```

## 日志格式

当 IP 地址或 NAT 类型变更时，脚本会在 `public_ip_address.txt` 文件中记录以下格式的日志：

```
[2026-02-03 21:50:03] Public IP Address Changed:
[2026-02-03 21:50:03] IPv4：192.0.2.1；IPv6：2001:db8:1234:5678::1
[2026-02-03 21:50:03] 您的网络 IPv6 访问优先。
[2026-02-03 21:50:03] 您当前网络类型：【NAT1】FullCone NAT (全锥形)。
[2026-02-03 21:50:03] [stun stun.miwifi.com:3478] 返回结果：Primary: Independent Mapping, Independent Filter, random port, will hairpin
```

## NAT 类型说明

脚本支持检测以下 NAT 类型：

| 类型 | 描述 | 穿透难度 |
|------|------|----------|
| NAT1 | FullCone NAT (全锥形) | 极易 |
| NAT2 | Restricted Cone NAT (受限锥形) | 容易 |
| NAT3 | Port Restricted Cone NAT (端口受限锥形) | 中等 |
| NAT4 | Symmetric NAT (对称形) | 极难 |
| Open Internet | 尊贵的公网 IP 用户 | 无限制 |

## 配置参数

脚本中的主要配置参数可以根据需要修改：

- `CHECK_INTERVAL`：检测间隔（默认 600 秒，即 10 分钟）
- `IPV4_CHECK_URL`：IPv4 检测服务器地址
- `IPV6_CHECK_URL`：IPv6 检测服务器地址
- `NETWORK_PRIORITY_URL`：网络优先级检测服务器地址
- `STUN_SERVER`：STUN 服务器地址（默认 stun.miwifi.com）
- `STUN_PORT`：STUN 服务器端口（默认 3478）

## 注意事项

1. 为了获得最准确的 NAT 类型检测结果，建议安装 `stun-client` 工具
2. 脚本会在当前目录生成以下文件：
   - `public_ip_address.txt`：IP 地址变更日志
   - `.last_ip.txt`：上次检测的 IP 地址和 NAT 类型信息
   - `.ip_monitor.pid`：监控服务的进程 ID 文件
3. 脚本默认每 10 分钟检测一次，可以根据需要修改 `CHECK_INTERVAL` 参数

## 示例输出

### 测试模式输出
```
测试结果：
IPv4: 192.0.2.1
IPv6: 2001:db8:1234:5678::1
网络优先级: 您的网络 IPv6 访问优先。
NAT类型: NAT1 - FullCone NAT (全锥形)
本地IP: 192.168.1.100
STUN返回: Primary: Independent Mapping, Independent Filter, random port, will hairpin
IP地址或NAT类型已变更，已记录到 public_ip_address.txt
```

## 故障排除

- 如果 NAT 类型检测失败，请确保已安装 `stun-client` 工具
- 如果网络访问优先检测失败，请检查网络连接
- 如果脚本无法启动，请检查是否有足够的执行权限

## 系统要求

- Debian arm64 操作系统
- bash shell
- 网络连接
