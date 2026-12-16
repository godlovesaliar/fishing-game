#include "dualsense_fx.h"

#include <hidapi.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>

using namespace godot;

DualSenseFX::~DualSenseFX() {
    close();
}

bool DualSenseFX::read_feature(uint8_t id, size_t size, uint8_t *buf) {
    buf[0] = id;
    const int n = hid_get_feature_report(device, buf, size);
    return n >= int(size) - 1 && buf[0] == id;
}

bool DualSenseFX::open() {
    close();
    last_error = String();
    hid_device_info *list = hid_enumerate(ds::VENDOR_SONY, 0);
    String path;
    for (hid_device_info *it = list; it; it = it->next) {
        if (it->product_id == ds::PRODUCT_DUALSENSE || it->product_id == ds::PRODUCT_DUALSENSE_EDGE) {
            path = String(it->path);
            bluetooth = it->bus_type == HID_API_BUS_BLUETOOTH;
            break;
        }
    }
    hid_free_enumeration(list);
    if (path.is_empty()) {
        last_error = "no DualSense connected";
        return false;
    }
    device = hid_open_path(path.utf8().get_data());
    if (!device) {
        last_error = "could not open the DualSense (is Steam Input or DS4Windows holding it?)";
        return false;
    }
    hid_set_nonblocking(device, 1);
    // Reading calibration (0x05) and firmware (0x20) puts a Bluetooth DualSense in full report
    // mode, as SDL and Linux do. The firmware picks the rumble emulation (v2 from 2.21).
    uint8_t buf[64] = {0};
    read_feature(ds::FEATURE_REPORT_CALIBRATION, ds::FEATURE_REPORT_CALIBRATION_SIZE, buf);
    uint8_t fw[64] = {0};
    ds::FirmwareInfo info;
    const bool has_fw = read_feature(ds::FEATURE_REPORT_FIRMWARE_INFO, ds::FEATURE_REPORT_FIRMWARE_INFO_SIZE, fw) &&
            ds::parse_firmware_info(fw, sizeof(fw), info);
    output = ds::OutputState();
    output.vibration_v2 = !has_fw || info.update_version >= ds::VIBRATION_V2_MIN_UPDATE_VERSION;
    lightbar_released = false;
    return true;
}

void DualSenseFX::close() {
    if (device) {
        reset();
        send();
        hid_close(device);
    }
    device = nullptr;
}

void DualSenseFX::set_rumble(double p_weak, double p_strong) {
    output.motor_right = uint8_t(CLAMP(p_weak, 0.0, 1.0) * 255.0 + 0.5);
    output.motor_left = uint8_t(CLAMP(p_strong, 0.0, 1.0) * 255.0 + 0.5);
}

void DualSenseFX::set_trigger_off(bool p_right) {
    ds::trigger_off(p_right ? output.right_trigger : output.left_trigger);
}

void DualSenseFX::set_trigger_feedback(bool p_right, int p_position, int p_strength) {
    ds::trigger_feedback(p_position, p_strength, p_right ? output.right_trigger : output.left_trigger);
}

void DualSenseFX::set_trigger_weapon(bool p_right, int p_start, int p_end, int p_strength) {
    ds::trigger_weapon(p_start, p_end, p_strength, p_right ? output.right_trigger : output.left_trigger);
}

void DualSenseFX::set_trigger_vibration(bool p_right, int p_position, int p_amplitude, int p_frequency) {
    ds::trigger_vibration(p_position, p_amplitude, p_frequency, p_right ? output.right_trigger : output.left_trigger);
}

void DualSenseFX::set_lightbar(const Color &p_color) {
    output.red = uint8_t(CLAMP(p_color.r, 0.0f, 1.0f) * 255.0f + 0.5f);
    output.green = uint8_t(CLAMP(p_color.g, 0.0f, 1.0f) * 255.0f + 0.5f);
    output.blue = uint8_t(CLAMP(p_color.b, 0.0f, 1.0f) * 255.0f + 0.5f);
}

void DualSenseFX::set_player_leds(int p_mask) {
    output.player_leds = uint8_t(p_mask & 0x1F);
}

void DualSenseFX::reset() {
    const bool v2 = output.vibration_v2;
    output = ds::OutputState();
    output.vibration_v2 = v2;
}

bool DualSenseFX::send() {
    if (!device) return false;
    ds::OutputState s = output;
    s.lightbar_setup = !lightbar_released;
    uint8_t report[ds::OUTPUT_REPORT_BT_SIZE];
    const size_t n = ds::build_output_report(s, bluetooth, bt_seq, report);
    bt_seq = uint8_t((bt_seq + 1) & 0x0F);
    if (hid_write(device, report, n) < 0) {
        last_error = "the DualSense went away";
        hid_close(device);
        device = nullptr;
        return false;
    }
    lightbar_released = true;
    return true;
}

void DualSenseFX::_bind_methods() {
    ClassDB::bind_method(D_METHOD("open"), &DualSenseFX::open);
    ClassDB::bind_method(D_METHOD("close"), &DualSenseFX::close);
    ClassDB::bind_method(D_METHOD("is_open"), &DualSenseFX::is_open);
    ClassDB::bind_method(D_METHOD("is_bluetooth"), &DualSenseFX::is_bluetooth);
    ClassDB::bind_method(D_METHOD("get_last_error"), &DualSenseFX::get_last_error);
    ClassDB::bind_method(D_METHOD("set_rumble", "weak", "strong"), &DualSenseFX::set_rumble);
    ClassDB::bind_method(D_METHOD("set_trigger_off", "right"), &DualSenseFX::set_trigger_off);
    ClassDB::bind_method(D_METHOD("set_trigger_feedback", "right", "position", "strength"), &DualSenseFX::set_trigger_feedback);
    ClassDB::bind_method(D_METHOD("set_trigger_weapon", "right", "start", "end", "strength"), &DualSenseFX::set_trigger_weapon);
    ClassDB::bind_method(D_METHOD("set_trigger_vibration", "right", "position", "amplitude", "frequency"), &DualSenseFX::set_trigger_vibration);
    ClassDB::bind_method(D_METHOD("set_lightbar", "color"), &DualSenseFX::set_lightbar);
    ClassDB::bind_method(D_METHOD("set_player_leds", "mask"), &DualSenseFX::set_player_leds);
    ClassDB::bind_method(D_METHOD("reset"), &DualSenseFX::reset);
    ClassDB::bind_method(D_METHOD("send"), &DualSenseFX::send);
}
