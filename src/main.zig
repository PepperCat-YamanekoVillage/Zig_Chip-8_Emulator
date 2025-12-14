const std = @import("std");
const gui = @import("gui");
const key = @import("key");
const audio = @import("audio");
const chip8 = @import("chip-8.zig");

const ROM = "roms/WIPEOFF";

// excute 720Hz
const TIMER_INTERVAL_NS = std.time.ns_per_s / 720;
// screen/timer 60Hz
const EXEC_SLASH_FLAME = 720 / 60;

// キー入力の有効時間 ゲームによって調整すること
const KEY_LIFE = 30;

pub fn main() !void {
    var my_chip8 = try chip8.Chip8.init();
    defer my_chip8.deinit();
    my_chip8.loadFont();
    try my_chip8.loadROM(ROM);

    var my_gui = try gui.Gui.init(64, 32);
    defer my_gui.deinit();

    var input = key.Input.init();
    var allocator = std.heap.page_allocator;
    const keymap: [16]key.Key = .{
        key.Key.x, // 0
        key.Key.one, // 1
        key.Key.two, // 2
        key.Key.three, // 3
        key.Key.q, // 4
        key.Key.w, // 5
        key.Key.e, // 6
        key.Key.a, // 7
        key.Key.s, // 8
        key.Key.d, // 9
        key.Key.z, // A
        key.Key.c, // B
        key.Key.four, // C
        key.Key.r, // D
        key.Key.f, // E
        key.Key.v, // F
    };

    var my_audio = try audio.Audio.init(std.heap.page_allocator, 1);
    defer my_audio.deinit();

    var prng = std.Random.DefaultPrng.init(0x12345678);
    const rng = prng.random();

    var exec_count: u8 = 1;
    while (true) {
        const start = try std.time.Instant.now();

        const instruction = my_chip8.fetch();
        const X: u8 = @intCast((instruction >> 8) & 0xF);
        const Y: u8 = @intCast((instruction >> 4) & 0xF);
        const N: u8 = @intCast(instruction & 0xF);
        const NN: u8 = @intCast(instruction & 0xFF);
        const NNN: u16 = instruction & 0xFFF;

        switch (instruction) {
            // Clear screen
            0x00E0 => {
                for (my_chip8.display, 0..) |isPixelWhite, i| {
                    if (!isPixelWhite) continue;
                    my_chip8.display[i] = false;
                    my_gui.drawPoint(@intCast(i % 64), @intCast(i / 64), 0, 0, 0);
                }
            },
            // Jump
            0x1000...0x1FFF => {
                my_chip8.reg_pc = NNN;
            },
            // Subroutines
            0x00EE => {
                my_chip8.reg_pc = try my_chip8.pop();
            },
            0x2000...0x2FFF => {
                try my_chip8.push(my_chip8.reg_pc);
                my_chip8.reg_pc = NNN;
            },
            // Skip Conditionally
            0x3000...0x3FFF => {
                if (my_chip8.reg_v[X] == NN) {
                    my_chip8.reg_pc += 2;
                }
            },
            0x4000...0x4FFF => {
                if (my_chip8.reg_v[X] != NN) {
                    my_chip8.reg_pc += 2;
                }
            },
            0x5000...0x5FFF => {
                if (my_chip8.reg_v[X] == my_chip8.reg_v[Y]) {
                    my_chip8.reg_pc += 2;
                }
            },
            0x9000...0x9FFF => {
                if (my_chip8.reg_v[X] != my_chip8.reg_v[Y]) {
                    my_chip8.reg_pc += 2;
                }
            },
            // Set
            0x6000...0x6FFF => {
                my_chip8.reg_v[X] = NN;
            },
            // Add
            0x7000...0x7FFF => {
                my_chip8.reg_v[X] +%= NN;
            },
            // Logical and arithmetic instructions
            0x8000...0x8FFF => switch (instruction & 0xF) {
                // Set
                0x0 => {
                    my_chip8.reg_v[X] = my_chip8.reg_v[Y];
                },
                // Binary OR
                0x1 => {
                    my_chip8.reg_v[X] = my_chip8.reg_v[X] | my_chip8.reg_v[Y];
                },
                // Binary AND
                0x2 => {
                    my_chip8.reg_v[X] = my_chip8.reg_v[X] & my_chip8.reg_v[Y];
                },
                // Logical XOR
                0x3 => {
                    my_chip8.reg_v[X] = my_chip8.reg_v[X] ^ my_chip8.reg_v[Y];
                },
                // Add
                0x4 => {
                    const result = @addWithOverflow(my_chip8.reg_v[X], my_chip8.reg_v[Y]);
                    my_chip8.reg_v[X] = result[0];
                    my_chip8.reg_v[0xF] = @intCast(result[1]);
                },
                // Subtract
                0x5 => {
                    const result = @subWithOverflow(my_chip8.reg_v[X], my_chip8.reg_v[Y]);
                    my_chip8.reg_v[X] = result[0];
                    my_chip8.reg_v[0xF] = @intCast(1 ^ result[1]);
                },
                0x7 => {
                    const result = @subWithOverflow(my_chip8.reg_v[Y], my_chip8.reg_v[X]);
                    my_chip8.reg_v[X] = result[0];
                    my_chip8.reg_v[0xF] = @intCast(1 ^ result[1]);
                },
                // Shift
                0x6 => {
                    my_chip8.reg_v[0xF] = my_chip8.reg_v[X] & 0x1;
                    my_chip8.reg_v[X] = my_chip8.reg_v[X] >> 1;
                },
                0xE => {
                    my_chip8.reg_v[0xF] = my_chip8.reg_v[X] >> 7;
                    my_chip8.reg_v[X] = my_chip8.reg_v[X] << 1;
                },
                else => {},
            },
            // Set index
            0xA000...0xAFFF => {
                my_chip8.reg_index = NNN;
            },
            // Jump with offset
            0xB000...0xBFFF => {
                my_chip8.reg_pc = NNN + @as(u16, @intCast(my_chip8.reg_v[0]));
            },
            // Random
            0xC000...0xCFFF => {
                my_chip8.reg_v[X] = NN & rng.int(u8);
            },
            // Display
            0xD000...0xDFFF => {
                const x: u32 = @intCast(my_chip8.reg_v[X] % 64);
                const y: u32 = @intCast(my_chip8.reg_v[Y] % 32);
                my_chip8.reg_v[0xF] = 0;
                for (0..N) |i| {
                    const display_y = y + i;
                    if (display_y >= 32) break;
                    const sprite_data = my_chip8.ram[my_chip8.reg_index + i];
                    for (0..8) |j| {
                        const mj = 7 - j;
                        const display_x = x + j;
                        if (display_x >= 64) break;

                        const display_index = 64 * display_y + display_x;
                        const sprite_bit = (((sprite_data >> @intCast(mj)) & 1) == 1);
                        const display_bit = my_chip8.display[display_index];
                        if (sprite_bit and display_bit) {
                            my_chip8.reg_v[0xF] = 1;
                        }
                        if (sprite_bit) {
                            my_chip8.display[display_index] = !display_bit;
                            const brightness: u8 = if (display_bit) 0 else 255;
                            my_gui.drawPoint(@intCast(display_x), @intCast(display_y), brightness, brightness, brightness);
                        }
                    }
                }
            },
            0xE000...0xEFFF => switch (instruction & 0xFF) {
                // Skip if key
                0x9E => {
                    const keys = try input.readWithTTL(KEY_LIFE, &allocator);
                    defer allocator.free(keys);

                    const target_key = keymap[my_chip8.reg_v[X] % 16];
                    var isPressed = false;
                    for (keys) |ikey| {
                        if (ikey == target_key) {
                            isPressed = true;
                            break;
                        }
                    }
                    if (isPressed) {
                        my_chip8.reg_pc += 2;
                    }
                },
                0xA1 => {
                    const keys = try input.readWithTTL(KEY_LIFE, &allocator);
                    defer allocator.free(keys);

                    const target_key = keymap[my_chip8.reg_v[X] % 16];
                    var isPressed = false;
                    for (keys) |ikey| {
                        if (ikey == target_key) {
                            isPressed = true;
                            break;
                        }
                    }
                    if (!isPressed) {
                        my_chip8.reg_pc += 2;
                    }
                },
                else => {},
            },
            0xF000...0xFFFF => switch (instruction & 0xFF) {
                // Timers
                0x07 => {
                    my_chip8.reg_v[X] = my_chip8.timer_delay;
                },
                0x15 => {
                    my_chip8.timer_delay = my_chip8.reg_v[X];
                },
                0x18 => {
                    my_chip8.timer_sound = my_chip8.reg_v[X];
                },
                // Add to index
                0x1E => {
                    my_chip8.reg_index +%= @intCast(my_chip8.reg_v[X]);
                },
                // Get key
                0x0A => {
                    const keys = try input.readWithTTL(KEY_LIFE, &allocator);
                    defer allocator.free(keys);

                    var isPressed = false;
                    for (keys) |ikey| {
                        for (keymap, 0..) |tkey, i| {
                            if (ikey == tkey) {
                                isPressed = true;
                                my_chip8.reg_v[X] = @intCast(i);
                                break;
                            }
                        }
                        if (isPressed) break;
                    }
                    if (!isPressed) {
                        my_chip8.reg_pc -= 2;
                    }
                },
                // Font Character
                0x29 => {
                    my_chip8.reg_index = @intCast(0x50 + my_chip8.reg_v[X] * 5);
                },
                // Binary-coded decimal conversion
                0x33 => {
                    my_chip8.ram[my_chip8.reg_index] = my_chip8.reg_v[X] / 100;
                    my_chip8.ram[my_chip8.reg_index + 1] = (my_chip8.reg_v[X] / 10) % 10;
                    my_chip8.ram[my_chip8.reg_index + 2] = my_chip8.reg_v[X] % 10;
                },
                // Store and load memory
                0x55 => {
                    for (0..X + 1) |i| {
                        my_chip8.ram[my_chip8.reg_index + i] = my_chip8.reg_v[i];
                    }
                },
                0x65 => {
                    for (0..X + 1) |i| {
                        my_chip8.reg_v[i] = my_chip8.ram[my_chip8.reg_index + i];
                    }
                },
                else => {},
            },
            else => {},
        }

        // Exec 720Hzに調整
        const end = try std.time.Instant.now();
        const elapsed_nsec = end.since(start);
        if (elapsed_nsec < TIMER_INTERVAL_NS) {
            std.time.sleep(TIMER_INTERVAL_NS - elapsed_nsec);
        }
        input.incTTL();

        // Flame 60Hzに調整
        if (exec_count != EXEC_SLASH_FLAME) {
            exec_count += 1;
            continue;
        }
        exec_count = 1;

        if (my_chip8.timer_delay > 0) my_chip8.timer_delay -= 1;
        if (my_chip8.timer_sound > 0) my_chip8.timer_sound -= 1;
        if (my_chip8.timer_sound == 0 and !my_audio.isChannelUnused(0)) my_audio.removeWave(0);
        if (my_chip8.timer_sound > 0 and my_audio.isChannelUnused(0)) my_audio.setSignWave(0, 440, null, null, null);

        try my_gui.update();
        try my_audio.update();
    }
}
