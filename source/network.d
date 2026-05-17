import std.typecons;
import std.range.primitives;
import std.string;
import std.conv;
import std.algorithm;
import std.range;
import std.math;
import std.stdio;

import raylib; 
import dlua54.c.all;
import dlua54.all;

alias MAC = ubyte[3];
alias PortID = string;
alias Port = Tuple!(Node, "node", PortID, "port_id");

class Message {
	MAC source;
	MAC destination;
	string content;

	this(MAC source, MAC destination, string content) {
		this.source = source;
		this.destination = destination;
		this.content = content;
	}

	override string toString() {
		return "Message(" ~ source.to_string ~ ", "~ destination.to_string ~ ", '" ~ content ~ "')";
	}
}

class Node {
	PortID[] ports;
	Connection[PortID] connections;
	Vector2 position;

	this(PortID[] ports, Vector2 position = Vector2()) {
		this.ports = ports;
		this.position = position;
	}

	void send(Message message, PortID port) {
		if (port in connections) {
			Connection connection = connections[port];
			connection.send(message, Port(this, port));
		}
	}

	void receive(Message message, PortID port) {} 
}

class Hub : Node {
	this(PortID[] ports, Vector2 position = Vector2()) {
		super(ports, position);
	}
	override void receive(Message message, PortID port_id) {
		foreach (p; ports) {
			if (p == port_id) continue;
			if (port_id in connections) {
				send(message, p);
			}
		}
	}
}

class Host : Node {
	const MAC address;
	LuaConcurrentState conclua;
	Message[][PortID] received_messages;

	this(MAC address, PortID[] ports, Vector2 position = Vector2(), string filename) {
		this.address = address;
		this.conclua = new LuaConcurrentState(filename);
		register_net_library(conclua.clua);
		super(ports, position);
	}

	void register_net_library(lua_State* L) {
		L.lua_newtable();
		L.lua_pushlightuserdata(cast(void*) this);
		L.lua_pushcclosure(&lua_net_receive!(ReadType.MY), 1);
		L.lua_setfield(-2, "receive");
		L.lua_pushlightuserdata(cast(void*) this);
		L.lua_pushcclosure(&lua_net_receive!(ReadType.ANY), 1);
		L.lua_setfield(-2, "receive_any");
		L.lua_pushlightuserdata(cast(void*) this);
		L.lua_pushcclosure(&lua_net_send, 1);
		L.lua_setfield(-2, "send");
		L.lua_pushstring(address.to_string.toStringz);
		L.lua_setfield(-2, "mac");
		L.lua_setglobal("net");
	}

	enum ReadType {
		ANY,
		MY
	}

	static extern(C) int lua_net_receive(ReadType read_type)(lua_State* L) {
		Host host = cast(Host) L.lua_touserdata(lua_upvalueindex(1));
		if (!L.lua_isstring(1)) L.throw_argument_error(1, LUA_TSTRING, L.lua_type(1));
		auto port_id = L.lua_tostring(1).to!string;
		Message msg = null;
		do {
			static if (read_type == ReadType.ANY) {
				msg = host.read_any(port_id);
			} else static if (read_type == ReadType.MY) {
				msg = host.read_my(port_id);
			} else {
				static assert(false);
			}
		} while (msg !is null && msg.destination != host.address);
		if (msg is null) {
			L.lua_pushnil();
			return 1;
		}
		
		L.lua_newtable();
		L.lua_pushstring(msg.source.to_string.toStringz);
		L.lua_setfield(-2, "source");
		L.lua_pushstring(msg.destination.to_string.toStringz);
		L.lua_setfield(-2, "destination");
		L.lua_pushstring(msg.content.toStringz);
		L.lua_setfield(-2, "content");
		return 1;
	}

	static extern(C) int lua_net_send(lua_State* L) {
		Host host = cast(Host) L.lua_touserdata(lua_upvalueindex(1));

		if (!L.lua_istable(1)) L.throw_argument_error(1, LUA_TTABLE, L.lua_type(1));
		if (!L.lua_isstring(2)) L.throw_argument_error(2, LUA_TSTRING, L.lua_type(2));
		auto port_id = L.lua_tostring(2).to!string;

		L.lua_getfield(1, "source");
		if (!L.lua_isstring(-1)) L.throw_named_table_element_error(1, "source", LUA_TSTRING, L.lua_type(-1));
		string source_str = L.lua_tostring(-1).to!string;
		Nullable!MAC src = source_str.to_mac;
		if (src.isNull) {
			L.luaL_error(("Source address has wrong format. Expected 'xx:xx:xx', got " ~ source_str).toStringz);
		}
		MAC source = src.get;
		L.lua_pop(1);

		L.lua_getfield(1, "destination");
		if (!L.lua_isstring(-1)) L.throw_named_table_element_error(1, "destination", LUA_TSTRING, L.lua_type(-1));
		string dest_str = L.lua_tostring(-1).to!string;
		Nullable!MAC dest = dest_str.to_mac;
		if (dest.isNull) {
			L.luaL_error(("Destination address has wrong format. Expected 'xx:xx:xx', got " ~ dest_str).toStringz);
		}
		MAC destination = dest.get;
		L.lua_pop(1);

		L.lua_getfield(1, "content");
		if (!L.lua_isstring(-1)) L.throw_named_table_element_error(1, "content", LUA_TSTRING, L.lua_type(-1));
		string content = L.lua_tostring(-1).to!string;
		L.lua_pop(1);


		Message msg = new Message(source, destination, content);
		host.send(msg, port_id);

		writeln(msg.to!string);

		return 0;
	}

	override void receive(Message message, PortID port) {
		received_messages[port] ~= message;
	} 

	Message read_any(PortID port) {
		if (port in received_messages) {
			auto ref message_queue = received_messages[port];
			if (message_queue.length <= 0) return null;
			Message message = message_queue[0];
			message_queue.popFront;
			return message;
		}
		return null;
	}

	Message read_my(PortID port) {
		Message message;
		do {
			message = read_any(port);
		} while (message !is null && message.destination != address);
		return message;
	}
}


class Connection {
	Port[2] ports;
	double transmission_speed;
	alias MessageMetadata = Tuple!(double, "travel_distance", Port, "source", bool, "is_selected");
	MessageMetadata[Message] message_metadata;

	this(Port port0, Port port1, double transmission_speed) {
		this.ports = [port0, port1];
		this.transmission_speed = transmission_speed;
		ports[0].node.connections[ports[0].port_id] = this;
		ports[1].node.connections[ports[1].port_id] = this;
	}

	~this() {
		if (ports[0].port_id in ports[0].node.connections)
			ports[0].node.connections.remove(ports[0].port_id);
		if (ports[1].port_id in ports[1].node.connections)
			ports[1].node.connections.remove(ports[1].port_id);
	}

	@property double length() {
		return ports[0].node.position.Vector2Distance(ports[1].node.position);
	} 

	Nullable!Vector2 message_position(Message message) {
		if (auto meta = message in message_metadata) {
			Port destination = meta.source == ports[0] ? ports[1] : ports[0];
			Vector2 msg_position = Vector2Lerp(meta.source.node.position, destination.node.position, meta.travel_distance / length);
			return msg_position.nullable;
		}
		return Nullable!Vector2.init;
	}
		
	void transmit() {
		foreach(message, ref meta; message_metadata) {
			meta.travel_distance += transmission_speed;
			if (meta.travel_distance > length) {
				Port next_hop = ports[0] == meta.source ? ports[1] : ports[0];
				message_metadata.remove(message);
				next_hop.node.receive(message, next_hop.port_id);
			}
		}
	}

	void send(ref Message message, Port source) {
		message_metadata[message] = MessageMetadata(0.0, source, false);
	}
}

Nullable!MAC to_mac(string input) {
	try {
		return input.splitter(":").map!(part => to!ubyte(part, 16)).array.to!MAC.nullable;
	} catch (Exception e) {
		return Nullable!MAC.init;
	}
}

string to_string(MAC input) {
	return input[].map!(part => format("%02x", part)).join(":").to!string;
}

