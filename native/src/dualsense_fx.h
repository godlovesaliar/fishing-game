// DualSenseFX: just the DualSense outputs the game needs (adaptive triggers, rumble, light bar,
// player LEDs) over USB or Bluetooth through hidapi. Buttons and sticks still come from Godot.
// The report layouts are in ds_protocol.* (from godot-dualsense-native, MIT, see third_party/).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/string.hpp>

#include "ds_protocol.h"

struct hid_device_;

namespace godot {

class DualSenseFX : public RefCounted {
    GDCLASS(DualSenseFX, RefCounted)

    hid_device_ *device = nullptr;
    bool bluetooth = false;
    bool lightbar_released = false;
    uint8_t bt_seq = 0;
    ds::OutputState output;
    String last_error;

    bool read_feature(uint8_t id, size_t size, uint8_t *buf);

protected:
    static void _bind_methods();

public:
    ~DualSenseFX() override;

    // Opens the first DualSense (or Edge) found. False if none is connected.
    bool open();
    void close();
    bool is_open() const { return device != nullptr; }
    bool is_bluetooth() const { return bluetooth; }
    String get_last_error() const { return last_error; }

    void set_rumble(double p_weak, double p_strong);
    void set_trigger_off(bool p_right);
    void set_trigger_feedback(bool p_right, int p_position, int p_strength);
    void set_trigger_weapon(bool p_right, int p_start, int p_end, int p_strength);
    void set_trigger_vibration(bool p_right, int p_position, int p_amplitude, int p_frequency);
    void set_lightbar(const Color &p_color);
    void set_player_leds(int p_mask);
    void reset();
    // Writes one output report with everything above. False if the controller went away.
    bool send();
};

}  // namespace godot
