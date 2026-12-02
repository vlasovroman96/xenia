module pix.server.server;

import std.container.array : Array;

import dix.dixstruct_priv : ClientPtr, ClientRec;
import build.xorg_server;
import os.osinit;
import dix.dispatch;
import dix.globals;
import std.algorithm;

struct XServer {
	Array!ClientPtr clients;
	ClientPtr serverClient;
	int currentMaxClients; 

	void initClients() {
		clients.length = MAXCLIENTS;

		server.clients[0..LimitClients] = null;

		serverClient = new ClientRec;
		InitClient(server.serverClient, 0, null);
		server.clients[0] = server.serverClient;
		currentMaxClients = 1;
	}

	@nogc nothrow
	auto activeClients() {
		return clients[0..currentMaxClients].filter!(a => a != null);
	}

	@nogc nothrow
	void reduce() {
		while (!server.clients[currentMaxClients - 1])
            currentMaxClients--;
	}

	@nogc nothrow ClientPtr safeGetClient(size_t idx) {
		if(idx < currentMaxClients)
			return clients[idx];
		return null;
	}

	void initABI() {
		import abi.server;
		abi.server.clients = clients.data[0..MAXCLIENTS];
		abi.server.serverClient = this.serverClient;
		abi.server.currentMaxClients = &this.currentMaxClients;
	}

	@nogc nothrow
	size_t getActiveClientsCount() const => currentMaxClients;
}

__gshared XServer server;