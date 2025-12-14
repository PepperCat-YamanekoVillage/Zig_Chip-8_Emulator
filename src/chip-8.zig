const std = @import("std");

pub const Chip8 = struct {
    ram: [4096]u8,
    display: [64 * 32]bool,
    reg_pc: u16,
    reg_index: u16,
    stack: std.ArrayList(u16),
    timer_delay: u8,
    timer_sound: u8,
    reg_v: [16]u8,

    allocator: std.mem.Allocator,

    pub fn init() !Chip8 {
        const my_allocator = std.heap.page_allocator;

        return .{
            .ram = [_]u8{0} ** 4096,
            .display = [_]bool{false} ** (64 * 32),
            .reg_pc = 0x200,
            .reg_index = 0,
            .stack = std.ArrayList(u16).init(my_allocator),
            .timer_delay = 0,
            .timer_sound = 0,
            .reg_v = [_]u8{0} ** 16,

            .allocator = my_allocator,
        };
    }

    pub fn deinit(self: *Chip8) void {
        self.stack.deinit();
    }

    pub fn loadFont(self: *Chip8) void {
        const font_start: usize = 0x50;
        const fontset = [_]u8{
            0xF0, 0x90, 0x90, 0x90, 0xF0, // 0
            0x20, 0x60, 0x20, 0x20, 0x70, // 1
            0xF0, 0x10, 0xF0, 0x80, 0xF0, // 2
            0xF0, 0x10, 0xF0, 0x10, 0xF0, // 3
            0x90, 0x90, 0xF0, 0x10, 0x10, // 4
            0xF0, 0x80, 0xF0, 0x10, 0xF0, // 5
            0xF0, 0x80, 0xF0, 0x90, 0xF0, // 6
            0xF0, 0x10, 0x20, 0x40, 0x40, // 7
            0xF0, 0x90, 0xF0, 0x90, 0xF0, // 8
            0xF0, 0x90, 0xF0, 0x10, 0xF0, // 9
            0xF0, 0x90, 0xF0, 0x90, 0x90, // A
            0xE0, 0x90, 0xE0, 0x90, 0xE0, // B
            0xF0, 0x80, 0x80, 0x80, 0xF0, // C
            0xE0, 0x90, 0x90, 0x90, 0xE0, // D
            0xF0, 0x80, 0xF0, 0x80, 0xF0, // E
            0xF0, 0x80, 0xF0, 0x80, 0x80, // F
        };

        for (fontset, 0..) |b, i| {
            self.ram[font_start + i] = b;
        }
    }

    pub fn loadROM(self: *Chip8, filepath: []const u8) !void {
        const ram_size = 4096;
        const rom_start = 0x200;
        var buffer: [ram_size - rom_start]u8 = undefined;

        const file = try std.fs.cwd().openFile(filepath, .{});
        defer file.close();

        const bytes_read = try file.read(&buffer);

        for (0..bytes_read) |i| {
            self.ram[rom_start + i] = buffer[i];
        }
    }

    pub fn fetch(self: *Chip8) u16 {
        const hi = self.ram[self.reg_pc];
        const lo = self.ram[self.reg_pc + 1];
        self.reg_pc += 2;
        return (@as(u16, hi) << 8) | @as(u16, lo);
    }

    pub fn push(self: *Chip8, value: u16) !void {
        try self.stack.append(value);
    }

    pub fn pop(self: *Chip8) !u16 {
        if (self.stack.items.len == 0)
            return error.StackUnderflow;

        return self.stack.pop().?;
    }
};
