module abi.server;

import build.xlibre_server;
// import dix.globals;
import dix.dixstruct_priv;

ClientPtr[MAXCLIENTS] clients;
ClientPtr serverClient;
// int* currentMaxClients;