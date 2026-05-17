if net.mac == "01:12:a2" then
	 net.send({
				 source = net.mac,
				 destination = "01:12:a1",
				 content = 'hi'
						}, 'eth0')
end

while true do
	 local msg = net.receive('eth0')

	 if msg ~= nil then
			print(msg.content)

			net.send({
						source = net.mac,
						destination = msg.source,
						content = 'hi'
							 }, 'eth0')
	 else
			coroutine.yield()
	 end
end
