module netrunner;

import std.stdio;
import std.string : toStringz;
import std.conv;
import std.typecons;

import raylib; 
import dlua54.c.all;
import dlua54.all;
import network; 

bool paused = false;
Node[] nodes;
Connection[] connections;
Window[] windows;

const DRAW_HOST_RADIUS = 10;
const DRAW_MESSAGE_RADIUS = 7;
const DRAW_CONNECTION_THICKNESS = 5;
const TRANSMISSION_SPEED = 4;

Font iosevka;
Font droidsans;

int fontsize = 10;

void main()
{
	raytest();
}

void raytest() {
    validateRaylibBinding();
    InitWindow(1080, 720, "Netrunner");
    SetTargetFPS(60);
		SetTextureFilter(droidsans.texture, TextureFilter.TEXTURE_FILTER_BILINEAR);
		auto host1 = new Host(to_mac("01:12:a2").get, ["eth0"], Vector2(100, 400), "lua_scripts/host1.lua");
		auto host2 = new Host(to_mac("01:12:a1").get, ["eth0"], Vector2(600, 400), "lua_scripts/host1.lua");
		auto hub1 = new Hub(["1", "2", "3"], Vector2(300, 200));
		auto hub2 = new Hub(["1", "2", "3"], Vector2(300, 100));
		nodes ~= host1;
		nodes ~= host2;
		nodes ~= hub1;
		nodes ~= hub2;
		auto conn1 = new Connection(Port(host1, host1.ports[0]), Port(hub1, hub1.ports[0]), TRANSMISSION_SPEED);
		connections ~= conn1;
		auto conn2 = new Connection(Port(host2, host2.ports[0]), Port(hub1, hub1.ports[1]), TRANSMISSION_SPEED);
		connections ~= conn2;
		auto conn3 = new Connection(Port(hub1, hub1.ports[2]), Port(hub2, hub2.ports[0]), TRANSMISSION_SPEED);
		connections ~= conn3;
    while (!WindowShouldClose())
    {
			if (!paused) {
				LuaConcurrentState.execute_time_slice_for_all();
				foreach(conn; connections) {
					conn.transmit;
				}
			}
			draw();

			if (IsKeyPressed(KeyboardKey.KEY_SPACE))
				paused = !paused;
			if (IsKeyPressed(KeyboardKey.KEY_PERIOD)) {
				writeln("\n<output host1>");
				writeln(host1.conclua.lua.output);
				writeln("<output host2>");
				writeln(host2.conclua.lua.output);
				writeln("<errors host1>");
				writeln(host1.conclua.lua.errors);
				writeln("<errors host2>");
				writeln(host2.conclua.lua.errors);
			}
			if (IsMouseButtonPressed(MouseButton.MOUSE_BUTTON_RIGHT)) {
				foreach (conn; connections) {
					foreach (msg, meta; conn.message_metadata) {
						auto msg_pos = conn.message_position(msg);
						assert(!msg_pos.isNull);
						if (GetMousePosition.CheckCollisionPointCircle(msg_pos.get, DRAW_MESSAGE_RADIUS)) {
							windows ~= Window(GetMousePosition, 100, 200, "Message", [Window.Section("source", msg.source.to_string)]);
						}
					}
				}
			}
			if (IsKeyPressed(KeyboardKey.KEY_KP_ADD))
				fontsize++;
			if (IsKeyPressed(KeyboardKey.KEY_KP_SUBTRACT))
				fontsize--;
    }
    CloseWindow();
}

void draw() {
	BeginDrawing();
	ClearBackground(Colors.BLACK);
	// DrawTextEx(droidsans, (fontsize.to!string ~ " the quick brown fox jumps over the lazy dog").toStringz, Vector2(10, 10), fontsize, 0, Colors.WHITE);
	foreach (conn; connections) {
		draw_connection(conn);
		foreach (msg, meta; conn.message_metadata) {
			draw_message(conn, msg);
		}
	}
	foreach (node; nodes) {
		if (typeid(node) == typeid(Host)) {
			draw_host(node.to!Host);
		} else if (typeid(node) == typeid(Hub)) {
			draw_hub(node.to!Hub);
		}
	}
	foreach (window; windows) {
		window.draw;
	}
	EndDrawing();
}

void draw_connection(Connection conn) {
		DrawLineEx(conn.ports[0].node.position, conn.ports[1].node.position, DRAW_CONNECTION_THICKNESS, Color(200, 200, 0, 100));
}

void draw_message(Connection conn, ref Message msg) {
	auto msg_pos = conn.message_position(msg);
	if (!msg_pos.isNull)
		DrawCircleV(msg_pos.get, DRAW_MESSAGE_RADIUS, Colors.PINK);
	else
		assert(false);
}

void draw_host(Host host) {
	DrawCircleV(host.position, DRAW_HOST_RADIUS, Colors.BLUE);
}

void draw_hub(Hub hub) {
	DrawCircleV(hub.position, DRAW_HOST_RADIUS, Colors.YELLOW);
}

struct Window {
	Vector2 position;
	int width;
	int height;
	string title;
	alias Section = Tuple!(string, "name", string, "value");
	Section[] sections;

	void draw() {
		DrawRectangle(position.x.to!int, position.y.to!int, width, 15, Color(0,200,200,100));
		DrawRectangle(position.x.to!int, position.y.to!int, width, height, Color(0,200,200,100));
		DrawTextEx(droidsans, title.toStringz, position, 24, 1, Colors.WHITE);
	}
}
