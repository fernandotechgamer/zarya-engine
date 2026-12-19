--!strict
-- parallel luau stuff
-- the worker script uses actor:BindToMessageParallel, pool clones it into actors
-- actors cant return values so write results to a SharedTable

local Parallel = {}

-- splitting work
export type Range = { first: number, last: number }

-- chunkRange(10, 3) -> 1-4, 5-7, 8-10
function Parallel.chunkRange(count: number, chunks: number): { Range }
	local ranges = table.create(chunks) :: { Range }
	local base = count // chunks
	local extra = count % chunks
	local first = 1

	for i = 1, chunks do
		local size = base + (if i <= extra then 1 else 0)
		if size > 0 then
			table.insert(ranges, { first = first, last = first + size - 1 })
			first += size
		end
	end

	return ranges
end

-- interlacing, stride 4 means frame 0 does rows 0,4,8 frame 1 does 1,5,9 etc
function Parallel.interlacedRows(height: number, stride: number, frame: number): { number }
	local rows = {}
	for y = frame % stride, height - 1, stride do
		table.insert(rows, y)
	end
	return rows
end

-- worker pool
local WorkerPool = {}
WorkerPool.__index = WorkerPool

export type WorkerPool = typeof(setmetatable(
	{} :: {
		actors: { Actor },
		folder: Folder,
		nextIndex: number,
	},
	WorkerPool
))

-- parent has to be somewhere scripts actually run
-- setup runs on each actor before it goes live, use it to give workers what they need
function WorkerPool.new(workerTemplate: BaseScript, workerCount: number, parent: Instance, setup: ((Actor) -> ())?): WorkerPool
	local folder = Instance.new("Folder")
	folder.Name = "ZaryaWorkers"

	local actors = table.create(workerCount) :: { Actor }
	for i = 1, workerCount do
		local actor = Instance.new("Actor")
		actor.Name = "Worker" .. i

		if setup then
			setup(actor)
		end

		local worker = workerTemplate:Clone()
		worker.Parent = actor
		worker.Enabled = true

		actor.Parent = folder
		actors[i] = actor
	end

	folder.Parent = parent

	return setmetatable({
		actors = actors,
		folder = folder,
		nextIndex = 1,
	}, WorkerPool)
end

function WorkerPool.size(self: WorkerPool): number
	return #self.actors
end

function WorkerPool.dispatch(self: WorkerPool, topic: string, ...: any)
	local actor = self.actors[self.nextIndex]
	self.nextIndex = self.nextIndex % #self.actors + 1
	actor:SendMessage(topic, ...)
end

-- first arg is the worker index
function WorkerPool.broadcast(self: WorkerPool, topic: string, ...: any)
	for index, actor in self.actors do
		actor:SendMessage(topic, index, ...)
	end
end

function WorkerPool.destroy(self: WorkerPool)
	self.folder:Destroy()
	table.clear(self.actors)
end

Parallel.WorkerPool = WorkerPool

return Parallel
