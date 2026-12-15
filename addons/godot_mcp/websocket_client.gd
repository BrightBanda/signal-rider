extends Node

signal connected
signal disconnected
signal data_received(data: PackedByteArray)
signal error(message: String)

var _websocket: WebSocketPeer
var _host: String
var _port: int
var _connected: bool = false
var _polling: bool = false

func connect_to_server(host: String, port: int) -> Error:
	_host = host
	_port = port
	_websocket = WebSocketPeer.new()
	_websocket.outbound_buffer_size = 16 * 1024 * 1024
	
	var err: Error = _websocket.connect_to_host("ws://%s:%d" % [host, port], [])
	if err != OK:
		return err
	
	_polling = true
	return OK

func _process(_delta: float) -> void:
	if not _polling or not _websocket:
		return
	
	_websocket.poll()
	
	var state := _websocket.get_ready_state()
	
	match state:
		WebSocketPeer.STATE_CONNECTING:
			pass
		
		WebSocketPeer.STATE_OPEN:
			if not _connected:
				_connected = true
				connected.emit()
			
			while _websocket.get_available_packet_count() > 0:
				var packet := _websocket.get_packet()
				data_received.emit(packet)
		
		WebSocketPeer.STATE_CLOSING:
			pass
		
		WebSocketPeer.STATE_CLOSED:
			if _connected:
				_connected = false
				disconnected.emit()
			_websocket = null
			_polling = false

func send_data(data: PackedByteArray) -> void:
	if _websocket and _websocket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_websocket.send_text(data.get_string_from_utf8())

func send_text(text: String) -> void:
	if _websocket and _websocket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_websocket.send_text(text)

func close() -> void:
	if _websocket:
		_websocket.close()
		_websocket = null
	_connected = false
	_polling = false

func is_client_connected() -> bool:
	return _connected
