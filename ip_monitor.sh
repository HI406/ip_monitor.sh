#!/bin/bash

# IP地址监控脚本
# 功能：每隔10分钟查询公网IP地址，记录地址变更
# 适用平台：Debian arm64

# 配置参数
LOG_FILE="public_ip_address.txt"
LAST_IP_FILE=".last_ip.txt"
PID_FILE=".ip_monitor.pid"
CHECK_INTERVAL=600  # 10分钟，单位秒

# 检测服务器地址
IPV4_CHECK_URL="4.ipw.cn"
IPV6_CHECK_URL="6.ipw.cn"
NETWORK_PRIORITY_URL="test.ipw.cn"
STUN_SERVER="stun.miwifi.com"
STUN_PORT=3478

# 函数：获取当前时间，格式：2026-02-03 21:34:33
get_current_time() {
    date "+%Y-%m-%d %H:%M:%S"
}

# 函数：查询IPv4地址
query_ipv4() {
    local ipv4=$(curl -s $IPV4_CHECK_URL)
    echo "$ipv4"
}

# 函数：查询IPv6地址
query_ipv6() {
    local ipv6=$(curl -s $IPV6_CHECK_URL)
    echo "$ipv6"
}

# 函数：测试网络访问优先级
query_network_priority() {
    local result=$(curl -s $NETWORK_PRIORITY_URL)
    # 判断返回结果是否为IPv6地址格式
    if [[ "$result" =~ ^[0-9a-fA-F:.]+$ ]] && [[ "$result" =~ : ]]; then
        echo "您的网络 IPv6 访问优先。"
    else
        echo "您的网络 IPv4 访问优先。"
    fi
}

detect_nat_type() {
    local public_ip=$1
    local local_ip=$2
    local stun_raw_output=""
    local primary_line=""
    local return_value=""
    
    # 检查是否安装了stun或stunclient工具
    if command -v stun > /dev/null 2>&1; then
        stun_raw_output=$(stun $STUN_SERVER:$STUN_PORT 2>&1)
        # 提取Primary行
        primary_line=$(echo "$stun_raw_output" | grep -i "primary:" | head -n 1)
        # 提取返回值
        return_value=$(echo "$stun_raw_output" | grep -i "return value is" | head -n 1 | awk '{print $NF}')
        
        if [ -z "$primary_line" ] && [ -z "$return_value" ]; then
            # 命令执行失败，返回错误信息
            echo "Error|NAT类型检测失败|命令执行错误: $stun_raw_output|"
            return
        fi
    elif command -v stunclient > /dev/null 2>&1; then
        stun_raw_output=$(stunclient --mode full $STUN_SERVER $STUN_PORT 2>&1)
        # 提取Primary行
        primary_line=$(echo "$stun_raw_output" | grep -i "primary:" | head -n 1)
        # 提取返回值
        return_value=$(echo "$stun_raw_output" | grep -i "return value is" | head -n 1 | awk '{print $NF}')
        
        if [ -z "$primary_line" ] && [ -z "$return_value" ]; then
            # 命令执行失败，返回错误信息
            echo "Error|NAT类型检测失败|命令执行错误: $stun_raw_output|"
            return
        fi
    else
        # 如果没有stun工具，尝试使用公网IP和本地IP估算NAT类型
        # 这是一个简化的方法，实际NAT类型需要通过STUN协议检测
        if [ -n "$public_ip" ] && [ -n "$local_ip" ] && [ "$public_ip" == "$local_ip" ]; then
            echo "Open Internet|尊贵的公网 IP 用户||0x000001"
        else
            # 否则默认为NAT3
            echo "NAT3|Port Restricted Cone NAT (端口受限锥形)||"
        fi
        return
    fi
    
    # 根据返回值判断NAT类型
    case "$return_value" in
        "0x000001")
            echo "Open Internet|尊贵的公网 IP 用户|$primary_line|$return_value"
            ;;
        "0x000002")
            echo "NAT1|FullCone NAT (全锥形)|$primary_line|$return_value"
            ;;
        "0x000003")
            echo "NAT2|Restricted Cone NAT (受限锥形)|$primary_line|$return_value"
            ;;
        "0x000004")
            echo "NAT3|Port Restricted Cone NAT (端口受限锥形)|$primary_line|$return_value"
            ;;
        "0x000005")
            echo "NAT4|Symmetric NAT (对称形)|$primary_line|$return_value"
            ;;
        "0x00000b")
            echo "Firewall|防火墙阻挡|$primary_line|$return_value"
            ;;
        "0x000019"|"0x00001c")
            echo "Blocked|无法连接STUN服务器|$primary_line|$return_value"
            ;;
        *)
            # 如果没有返回值，根据Primary行判断
            if [[ "$primary_line" =~ [Ii]ndependent[[:space:]]+[Mm]apping ]] && [[ "$primary_line" =~ [Ii]ndependent[[:space:]]+[Ff]ilter ]]; then
                echo "NAT1|FullCone NAT (全锥形)|$primary_line|$return_value"
            elif [[ "$primary_line" =~ [Ii]ndependent[[:space:]]+[Mm]apping ]] && [[ "$primary_line" =~ [Aa]ddress[[:space:]]+[Dd]ependent[[:space:]]+[Ff]ilter ]]; then
                echo "NAT2|Restricted Cone NAT (受限锥形)|$primary_line|$return_value"
            elif [[ "$primary_line" =~ [Ii]ndependent[[:space:]]+[Mm]apping ]] && [[ "$primary_line" =~ [Pp]ort[[:space:]]+[Dd]ependent[[:space:]]+[Ff]ilter ]]; then
                echo "NAT3|Port Restricted Cone NAT (端口受限锥形)|$primary_line|$return_value"
            elif [[ "$primary_line" =~ [Dd]ependent[[:space:]]+[Mm]apping ]]; then
                echo "NAT4|Symmetric NAT (对称形)|$primary_line|$return_value"
            else
                # 所有匹配都失败，使用默认值
                echo "NAT3|Port Restricted Cone NAT (端口受限锥形)|$primary_line|$return_value"
            fi
            ;;
    esac
}

# 函数：读取上次的IP和NAT信息
get_last_ip() {
    if [ -f "$LAST_IP_FILE" ]; then
        cat "$LAST_IP_FILE"
    else
        echo ""
    fi
}

# 函数：保存当前IP和NAT信息
save_current_ip() {
    local ipv4=$1
    local ipv6=$2
    local nat_info=$3
    # 只保存NAT类型和描述，不保存原始输出
    local nat_type=$(echo "$nat_info" | cut -d'|' -f1)
    local nat_desc=$(echo "$nat_info" | cut -d'|' -f2)
    echo "$ipv4|$ipv6|$nat_type|$nat_desc" > "$LAST_IP_FILE"
}

# 函数：检查IP或NAT类型是否变更
is_ip_changed() {
    local current_ipv4=$1
    local current_ipv6=$2
    local current_nat_info=$3
    local last_ip=$(get_last_ip)
    local last_ipv4=$(echo "$last_ip" | cut -d'|' -f1)
    local last_ipv6=$(echo "$last_ip" | cut -d'|' -f2)
    local last_nat_type=$(echo "$last_ip" | cut -d'|' -f3)
    local current_nat_type=$(echo "$current_nat_info" | cut -d'|' -f1)
    
    if [ "$current_ipv4" != "$last_ipv4" ] || [ "$current_ipv6" != "$last_ipv6" ] || [ "$current_nat_type" != "$last_nat_type" ]; then
        return 0  # 变更
    else
        return 1  # 未变更
    fi
}

# 函数：记录IP地址变更
log_ip_change() {
    local ipv4=$1
    local ipv6=$2
    local network_priority=$3
    local nat_info=$4
    local current_time=$(get_current_time)
    local nat_type=$(echo "$nat_info" | cut -d'|' -f1)
    local nat_desc=$(echo "$nat_info" | cut -d'|' -f2)
    local stun_primary=$(echo "$nat_info" | cut -d'|' -f3-)
    
    echo "[$current_time] Public IP Address Changed:" >> "$LOG_FILE"
    echo "[$current_time] IPv4：$ipv4；IPv6：$ipv6" >> "$LOG_FILE"
    echo "[$current_time] $network_priority" >> "$LOG_FILE"
    echo "[$current_time] 您当前网络类型：【$nat_type】$nat_desc。" >> "$LOG_FILE"
    if [ -n "$stun_primary" ]; then
        echo "[$current_time] [stun $STUN_SERVER:$STUN_PORT] 返回结果：$stun_primary" >> "$LOG_FILE"
    fi
    echo "" >> "$LOG_FILE"
}

# 主函数
main() {
    while true; do
        # 查询当前IP地址和网络信息
        ipv4=$(query_ipv4)
        ipv6=$(query_ipv6)
        network_priority=$(query_network_priority)
        local_ip=$(hostname -I | awk '{print $1}')
        nat_info=$(detect_nat_type "$ipv4" "$local_ip")
        
        # 检查是否变更
        if is_ip_changed "$ipv4" "$ipv6" "$nat_info"; then
            # 记录变更
            log_ip_change "$ipv4" "$ipv6" "$network_priority" "$nat_info"
            # 保存当前IP和NAT信息
            save_current_ip "$ipv4" "$ipv6" "$nat_info"
            echo "[$(get_current_time)] IP地址或NAT类型已变更，已记录到 $LOG_FILE"
        else
            echo "[$(get_current_time)] IP地址和NAT类型未变更"
        fi
        
        # 等待指定时间
        sleep $CHECK_INTERVAL
    done
}

# 函数：启动监控服务
start_monitor() {
    if [ -f "$PID_FILE" ]; then
        local pid=$(cat "$PID_FILE")
        if ps -p $pid > /dev/null 2>&1; then
            echo "监控服务已经在运行，PID: $pid"
            return 1
        else
            # PID文件存在但进程不存在，删除PID文件
            rm -f "$PID_FILE"
        fi
    fi
    
    # 启动监控服务
    echo "启动IP监控服务..."
    main &
    local pid=$!
    echo $pid > "$PID_FILE"
    echo "监控服务已启动，PID: $pid"
}

# 函数：停止监控服务
stop_monitor() {
    if [ -f "$PID_FILE" ]; then
        local pid=$(cat "$PID_FILE")
        if ps -p $pid > /dev/null 2>&1; then
            echo "停止监控服务，PID: $pid"
            kill $pid
            rm -f "$PID_FILE"
            echo "监控服务已停止"
        else
            echo "监控服务未运行，但存在PID文件，已清理"
            rm -f "$PID_FILE"
        fi
    else
        echo "监控服务未运行"
    fi
}

# 函数：查看监控服务状态
status_monitor() {
    if [ -f "$PID_FILE" ]; then
        local pid=$(cat "$PID_FILE")
        if ps -p $pid > /dev/null 2>&1; then
            echo "监控服务正在运行，PID: $pid"
        else
            echo "监控服务未运行，但存在PID文件"
        fi
    else
        echo "监控服务未运行"
    fi
}

# 启动脚本
if [ "$1" == "start" ]; then
    start_monitor
elif [ "$1" == "stop" ]; then
    stop_monitor
elif [ "$1" == "status" ]; then
    status_monitor
elif [ "$1" == "test" ]; then
    # 测试模式，执行一次查询
    ipv4=$(query_ipv4)
    ipv6=$(query_ipv6)
    network_priority=$(query_network_priority)
    local_ip=$(hostname -I | awk '{print $1}')
    nat_info=$(detect_nat_type "$ipv4" "$local_ip")
    nat_type=$(echo "$nat_info" | cut -d'|' -f1)
    nat_desc=$(echo "$nat_info" | cut -d'|' -f2)
    stun_primary=$(echo "$nat_info" | cut -d'|' -f3-)
    
    echo "测试结果："
    echo "IPv4: $ipv4"
    echo "IPv6: $ipv6"
    echo "网络优先级: $network_priority"
    echo "NAT类型: $nat_type - $nat_desc"
    echo "本地IP: $local_ip"
    if [ -n "$stun_primary" ]; then
        echo "STUN返回: $stun_primary"
    fi
    
    # 检查是否变更
    if is_ip_changed "$ipv4" "$ipv6" "$nat_info"; then
        log_ip_change "$ipv4" "$ipv6" "$network_priority" "$nat_info"
        save_current_ip "$ipv4" "$ipv6" "$nat_info"
        echo "IP地址或NAT类型已变更，已记录到 $LOG_FILE"
    else
        echo "IP地址和NAT类型未变更"
    fi
else
    echo "用法："
    echo "  ./ip_monitor.sh start  # 启动监控服务"
    echo "  ./ip_monitor.sh stop   # 停止监控服务"
    echo "  ./ip_monitor.sh status # 查看监控服务状态"
    echo "  ./ip_monitor.sh test   # 测试一次查询"
fi
