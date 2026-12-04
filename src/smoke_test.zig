//! Headless smoke tests: drive a cui_ctx with the software renderer, build a
//! real frame of components, and rasterize it. No window is opened.

const std = @import("std");
const zui = @import("zui.zig");

fn countLit(pixels: []const u8) usize {
    var lit: usize = 0;
    for (pixels) |b| {
        if (b != 0) lit += 1;
    }
    return lit;
}

test "headless frame builds, formats text and rasterizes" {
    var ui = try zui.Ui.createHeadless(320, 200, 1.0);
    defer ui.destroy();

    var on = true;
    var clicks: u32 = 7;

    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16, .gap = 8, .width = .fill, .height = .fill });
        defer ui.end();

        ui.heading("Hello from Zig", 2);
        ui.secondary("Immediate mode, no dependencies.");
        _ = ui.switch_("Notifications", &on, .{});

        {
            ui.row(.{ .gap = 8 });
            defer ui.end();
            if (ui.button("Click me", .{ .variant = .primary, .icon = zui.icon.plus }))
                clicks += 1;
            ui.spacer();
            ui.textf("Clicked {} times", .{clicks});
        }

        {
            ui.scroll(.{ .id = "list", .height = .fill });
            defer ui.end();
            var i: i32 = 0;
            while (i < 5) : (i += 1) {
                ui.pushIdInt(i);
                defer ui.end();
                _ = ui.checkbox("task", &on, .{});
            }
        }
    }
    ui.endFrame();

    const dd = ui.drawData();
    try std.testing.expect(dd.vertex_count > 0);

    const px = try std.testing.allocator.alloc(u8, 320 * 200 * 4);
    defer std.testing.allocator.free(px);
    @memset(px, 0);
    try ui.render(px);
    try std.testing.expect(countLit(px) > 1000);
}

test "text field binds the caller's buffer and reports flags" {
    var ui = try zui.Ui.createHeadless(200, 100, 1.0);
    defer ui.destroy();

    var buf: [64]u8 = @splat(0);
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 8 });
        defer ui.end();
        const flags = ui.input("field", &buf, .{ .placeholder = "type here", .width = .fill });
        try std.testing.expect(!flags.changed());
        try std.testing.expect(!flags.submitted());
        try std.testing.expectEqualStrings("", std.mem.sliceTo(&buf, 0));
    }
    ui.endFrame();
}

test "simulated mouse click presses a button" {
    var ui = try zui.Ui.createHeadless(320, 200, 1.0);
    defer ui.destroy();

    // CUI's own tests simulate clicks the same way: feed each event between
    // frames, hover first, then press for a frame, then release.
    var clicked = false;

    // frame: lay the button out and remember where it landed
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16 });
        defer ui.end();
        _ = ui.button("Press", .{ .width = .{ .px = 120 } });
    }
    ui.endFrame();
    const r = ui.lastRect();
    try std.testing.expect(r.w > 0 and r.h > 0);
    const cx = r.x + r.w / 2;
    const cy = r.y + r.h / 2;

    // hover for a frame
    ui.mouseMove(cx, cy);
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16 });
        defer ui.end();
        _ = ui.button("Press", .{ .width = .{ .px = 120 } });
    }
    ui.endFrame();

    // press for a frame
    ui.mouseButton(.left, true);
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16 });
        defer ui.end();
        _ = ui.button("Press", .{ .width = .{ .px = 120 } });
    }
    ui.endFrame();

    // release, then a settle frame
    ui.mouseButton(.left, false);
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16 });
        defer ui.end();
        if (ui.button("Press", .{ .width = .{ .px = 120 } })) clicked = true;
    }
    ui.endFrame();
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16 });
        defer ui.end();
        _ = ui.button("Press", .{ .width = .{ .px = 120 } });
    }
    ui.endFrame();

    try std.testing.expect(clicked);
}

test "tmp strings live for the frame and are NUL-terminated" {
    var ui = try zui.Ui.createHeadless(120, 80, 1.0);
    defer ui.destroy();
    ui.beginFrame(1.0 / 60.0);
    const s = ui.tmpFmt("{}-{}", .{ @as(u8, 42), true });
    try std.testing.expectEqualStrings("42-true", s);
    ui.endFrame();
}

test "generated components: charts, tables, string arrays, results" {
    var ui = try zui.Ui.createHeadless(420, 320, 1.0);
    defer ui.destroy();

    var seg: i32 = 1;
    const pct: f32 = 0.42;

    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 16, .gap = 8, .width = .fill, .height = .fill });
        defer ui.end();

        _ = ui.badge("v1.4.0", .{}); // opts struct with strings
        ui.progress_bar(pct, .{}); // renamed method, float by value

        // struct array with a folded pointer+count field (series values)
        const series = [_]zui.Series{
            .{ .name = "a", .values = &.{ 1.0, 2.0, 3.0, 2.5 } },
            .{ .name = "b", .values = &.{ 0.5, 1.5, 1.0, 2.0 } },
        };
        ui.line_chart("chart", &series, .{});

        // string array + int out-param
        _ = ui.segmented("seg", &.{ "A", "B", "C" }, &seg, .{});
        try std.testing.expect(seg == 1);

        // SCOPE_IF container: body runs only when the table opened
        const cols = [_]zui.TableColumn{
            .{ .title = "Name", .width = .fill },
            .{ .title = "Size" },
        };
        if (ui.table("t", &cols, .{})) {
            defer ui.end();
            _ = ui.table_row(false);
            _ = ui.table_row(false);
        }

        // query helpers
        try std.testing.expect(ui.lastId() != 0);
    }
    ui.endFrame();

    const dd = ui.drawData();
    try std.testing.expect(dd.vertex_count > 100);
}
test "unbalanced scopes are caught" {
    var ui = try zui.Ui.createHeadless(120, 80, 1.0);
    defer ui.destroy();
    ui.column(.{});
    try std.testing.expect(ui.scoped());
    ui.end();
    try std.testing.expect(!ui.scoped());
}

// Forces semantic analysis of every generated method and free function, so
// type errors anywhere in the generated surface fail the build.
fn refFns(comptime T: type) void {
    const info = @typeInfo(T).@"struct";
    inline for (info.decl_names) |d| {
        const D = @TypeOf(@field(T, d));
        if (@typeInfo(D) == .@"fn") {
            _ = &@field(T, d);
        }
    }
}

test "every declared function analyzes" {
    refFns(zui);
    refFns(zui.Ui);
    refFns(zui.App);
}

test "canvas callback paints and reports interaction rect" {
    var ui = try zui.Ui.createHeadless(200, 120, 1.0);
    defer ui.destroy();

    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 8 });
        defer ui.end();
        _ = ui.canvas("cv", .{ .px = 100 }, .{ .px = 50 }, {}, struct {
            fn paint(u: *zui.Ui, r: zui.Rect, _: void) void {
                u.draw_rect(r, .{ .tl = 4, .tr = 4, .br = 4, .bl = 4 }, zui.Color.rgb(0xFF0000));
            }
        }.paint);
    }
    ui.endFrame();

    const px = try std.testing.allocator.alloc(u8, 200 * 120 * 4);
    defer std.testing.allocator.free(px);
    @memset(px, 0);
    try ui.render(px);
    var reds: usize = 0;
    var i: usize = 0;
    while (i < px.len) : (i += 4) {
        if (px[i] > 200 and px[i + 1] == 0 and px[i + 2] == 0) reds += 1;
    }
    try std.testing.expect(reds > 100);
}

test "color picker edits the caller's color" {
    var ui = try zui.Ui.createHeadless(300, 200, 1.0);
    defer ui.destroy();

    var col = zui.Color.rgb(0x3366CC);
    ui.beginFrame(1.0 / 60.0);
    {
        ui.column(.{ .pad = 12 });
        defer ui.end();
        _ = ui.color_picker("pick", &col);
    }
    ui.endFrame();
    try std.testing.expectEqual(@as(u8, 0x33), col.r);
}

test "free utility functions" {
    // color math
    const mixed = zui.mix(zui.Color.rgb(0x000000), zui.Color.rgb(0xFFFFFF), 0.5);
    try std.testing.expect(mixed.r > 40 and mixed.r < 220); // OKLab midpoint is not sRGB 128
    // date round trip
    const today = zui.date_today();
    const days = zui.date_to_days(today);
    try std.testing.expectEqual(today, zui.date_from_days(days));
    // name lookups
    try std.testing.expectEqualStrings("Not Found", zui.http_reason(404));
    var next_out: i64 = 0;
    try std.testing.expect(zui.cron_next("* * * * *", 0, 0, &next_out));
    try std.testing.expect(next_out > 0);
}

test "focus scope, canvasEx, frameAlloc and input hook/dispatch" {
    var ui = try zui.Ui.createHeadless(320, 200, 1.0);
    defer ui.destroy();

    const HookState = struct {
        saw_key: bool = false,
        last_key: zui.Key = .none,
        saw_text: bool = false,
        consumed: usize = 0,
    };
    var hook_state = HookState{};
    ui.setInputHook(&hook_state, struct {
        fn onEvent(ev: zui.InputEvent, st: *HookState) bool {
            if (ev.kind == .key) {
                st.saw_key = true;
                st.last_key = ev.key;
                st.consumed += 1;
                return true;
            }
            if (ev.kind == .text) {
                st.saw_text = true;
            }
            return false;
        }
    }.onEvent);
    defer ui.clearInputHook();

    ui.key(.left_bracket, true, 0);
    ui.typeText("hi");
    try std.testing.expect(hook_state.saw_key);
    try std.testing.expectEqual(zui.Key.left_bracket, hook_state.last_key);
    try std.testing.expect(hook_state.saw_text);
    try std.testing.expectEqual(@as(usize, 1), hook_state.consumed);

    // Unregister before dispatching captured input, per CUI contract
    ui.clearInputHook();

    ui.beginFrame(1.0 / 60.0);
    var routed = false;
    ui.dispatchInput(
        .{ .kind = .key, .key = .semicolon, .down = true },
        &routed,
        struct {
            fn route(_: *zui.Ui, ev: zui.InputEvent, flag: *bool) bool {
                if (ev.kind == .key and ev.key == .semicolon and ev.down) {
                    flag.* = true;
                    return true;
                }
                return false;
            }
        }.route,
    );
    try std.testing.expect(routed);

    {
        ui.column(.{ .pad = 12, .gap = 8, .width = .fill, .height = .fill });
        defer ui.end();

        const scope_id = ui.makeId("pane");
        ui.pushFocusScope(scope_id, true);
        defer ui.end();

        const vals = ui.frameAlloc(f32, 4).?;
        try std.testing.expectEqual(@as(usize, 4), vals.len);
        try std.testing.expectEqual(@as(f32, 0), vals[0]);
        vals[0] = 3.5;

        const dup = ui.frame_strdup("hello");
        try std.testing.expectEqualStrings("hello", dup);

        var slider_val: f32 = 5.0;
        _ = ui.slider("Step", &slider_val, 0, 10, .{ .step = 1.0, .show_value = true });
        ui.textOpts("Selectable text", .{ .selectable = true });

        _ = ui.canvasEx(
            "editor",
            .{ .px = 120 },
            .{ .px = 60 },
            .{ .focusable = true, .component_input = true },
            vals[0],
            struct {
                fn paint(u: *zui.Ui, r: zui.Rect, _: f32) void {
                    u.draw_rect(r, .{ .tl = 2, .tr = 2, .br = 2, .bl = 2 }, zui.Color.rgb(0x224466));
                }
            }.paint,
        );
        const canvas_id = ui.lastId();
        ui.request_component_focus(canvas_id);
        ui.focus_id(canvas_id);
    }
    ui.endFrame();
}

test "v1.5+ components: board, title bar, touch, tree move and queries" {
    var ui = try zui.Ui.createHeadless(640, 480, 1.0);
    defer ui.destroy();

    // Multi-touch input + queries
    ui.input_touch(0, true, 100, 120);
    ui.beginFrame(1.0 / 60.0);
    {
        try std.testing.expectEqual(@as(i32, 1), ui.touch_count());
        try std.testing.expect(ui.touch_down(0));
        try std.testing.expect(ui.touch_pressed(0));
        const tp = ui.touch_pos(0);
        try std.testing.expectEqual(@as(f32, 100), tp.x);
        try std.testing.expectEqual(@as(f32, 120), tp.y);

        ui.column(.{ .width = .fill, .height = .fill });
        defer ui.end();

        // Title bar
        {
            ui.title_bar("tb", .{ .title = "Workspace", .icon = zui.icon.settings });
            defer ui.end();
            ui.spacer();
        }
        _ = ui.title_bar_hit_test(50, 20);

        // Board with in-out Rect and conditional scopes (including nested board guard)
        var view: zui.c.cui_node_view = std.mem.zeroes(zui.c.cui_node_view);
        var item1 = zui.Rect{ .x = 20, .y = 20, .w = 160, .h = 80 };
        var item2 = zui.Rect{ .x = 240, .y = 20, .w = 160, .h = 80 };
        if (ui.board("map", &view, .{ .height = .{ .px = 260 }, .minimap = true })) {
            defer ui.end();

            // Boards do not nest: inner board() must return false and not push end
            var nested_view: zui.c.cui_node_view = std.mem.zeroes(zui.c.cui_node_view);
            try std.testing.expect(!ui.board("nested", &nested_view, .{}));

            if (ui.board_item(1, &item1, .{ .tone = .accent })) {
                defer ui.end();
                ui.text("Node A");
            }
            if (ui.board_item(2, &item2, .{})) {
                defer ui.end();
                ui.text("Node B");
            }
            _ = ui.board_link(10, 1, 2, .{ .path = .elbow, .end_cap = .arrow, .label = "next" });
        }

        // Scroll reveal + JSON viewer + table reveal
        {
            ui.scroll(.{ .id = "sc", .height = .{ .px = 60 } });
            defer ui.end();
            ui.text("Row 0");
            const r0 = ui.lastId();
            ui.scroll_reveal("sc", r0);
        }

        _ = ui.json_view("jv", "{\"a\":1}", .{ .max_nodes = 64 });
        _ = ui.json_view_selected_path("jv");
        _ = ui.json_view_selected_value("jv");
        _ = ui.command_palette_query();

        const cols = [_]zui.TableColumn{
            .{ .title = "Count", .sortable = true, .descending_first = true },
        };
        if (ui.table("tbl", &cols, .{ .height = .{ .px = 80 } })) {
            defer ui.end();
            _ = ui.table_row(false);
            ui.table_cell_text("42");
            ui.table_reveal_row(0);
        }
    }
    ui.endFrame();

    // Free function tree_move with folded slice
    var nodes = [_]zui.c.cui_tree_node{
        .{ .parent = -1, .first_child = -1, .next_sibling = 1, .flags = 0 },
        .{ .parent = -1, .first_child = -1, .next_sibling = -1, .flags = 0 },
    };
    const new_root = zui.tree_move(&nodes, 0, &.{1}, 0, zui.c.CUI_TREE_DROP_BEFORE);
    try std.testing.expectEqual(@as(i32, 1), new_root);

    // AppDesc / WindowBackdrop / WindowPlacement / RendererKind compile-time surface checks
    const desc = zui.AppDesc{
        .title = "Backdrop",
        .renderer = .gpu,
        .custom_title_bar = true,
        .placement = .{ .x = 10, .y = 20, .width = 800, .height = 600, .has_position = true },
    };
    try std.testing.expectEqual(zui.RendererKind.gpu, desc.renderer);
    try std.testing.expectEqual(@as(c_int, 4), @intFromEnum(zui.WindowBackdrop.window));
}
