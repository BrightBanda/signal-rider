const WebSocket = require('ws');

const ws = new WebSocket('ws://127.0.0.1:6505');

ws.on('open', () => {
  console.log('Connected to MCP server');
  
  // Send a test command
  ws.send(JSON.stringify({
    id: "1",
    command: "get_node",
    params: { path: "/" }
  }));
});

ws.on('message', (data) => {
  console.log('Received:', data.toString());
});

ws.on('error', (err) => {
  console.log('Error:', err.message);
});

ws.on('close', (code, reason) => {
  console.log('Closed:', code, reason.toString());
});
