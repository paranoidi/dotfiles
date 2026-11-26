#!/bin/bash
# Smooth dynamic NVIDIA fan curve for RTX 2070 Super
# Optimized: only updates fan if change >= 2%
# Requires Coolbits enabled in Xorg

# Enable manual fan control
nvidia-settings -a "[gpu:0]/GPUFanControlState=1" >/dev/null

# Define fan curve points: TEMP:CURRENT_SPEED
CURVE=("30:35" "40:35" "50:40" "60:60" "70:80" "80:100")

# Poll interval. Each poll is an NV-CONTROL round-trip into Xorg, so keep it lazy.
POLL_SEC=${POLL_SEC:-20}

# Function: linear interpolation between curve points
interpolate_fan() {
    local temp=$1
    local i
    local t1 s1 t2 s2

    for ((i=0; i<${#CURVE[@]}-1; i++)); do
        t1=${CURVE[i]%%:*}
        s1=${CURVE[i]##*:}
        t2=${CURVE[i+1]%%:*}
        s2=${CURVE[i+1]##*:}

        if (( temp >= t1 && temp <= t2 )); then
            # Linear interpolation
            local speed=$(( s1 + (temp - t1)*(s2 - s1)/(t2 - t1) ))
            echo $speed
            return
        fi
    done

    # If below first point
    if (( temp < ${CURVE[0]%%:*} )); then
        echo ${CURVE[0]##*:}
        return
    fi

    # If above last point
    echo ${CURVE[-1]##*:}
}

# Initialize previous speed variable
PREV_SPEED=-1

# Main loop
while true; do
    TEMP=$(nvidia-settings -q GPUCoreTemp -t)
    SPEED=$(interpolate_fan "$TEMP")

    # Only update if change >= 2%
    DIFF=$(( SPEED > PREV_SPEED ? SPEED - PREV_SPEED : PREV_SPEED - SPEED ))
    if (( DIFF >= 2 )); then
        nvidia-settings -a "[fan:0]/GPUTargetFanSpeed=$SPEED" >/dev/null
        PREV_SPEED=$SPEED
        # Log speed and temperature
        echo "speed=$SPEED temp=$TEMP"
    fi
    sleep "$POLL_SEC"
done
