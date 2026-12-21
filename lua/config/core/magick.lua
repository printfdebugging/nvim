-- Writes images with ImageMagick in the background, a few commands at a time. A command writes to
-- a file of its own beside its target, and that file takes the target's name once it is complete,
-- so a target on disk is always a whole image.

local M = {}

local partial_count = 0

-- A queue that runs at most max_jobs commands at once and starts the next one as one ends. It is
-- called as queue(args, format, target, done): args read and change the image, as { file .. "[0]",
-- "-resize", "100x100>" }, format is the output format, such as png or webp, and done, if given, is
-- called on the main loop with whether target was written.
function M.queue(max_jobs)
	local waiting = {}
	local running = 0

	local function start()
		while running < max_jobs and #waiting > 0 do
			local job = table.remove(waiting, 1)
			running = running + 1
			partial_count = partial_count + 1
			local partial = ("%s.%d.part"):format(job.target, partial_count)
			local command = vim.list_extend({ "magick" }, job.args)
			table.insert(command, job.format .. ":" .. partial)
			vim.system(command, {}, function(result)
				local written = result.code == 0 and vim.uv.fs_rename(partial, job.target) == true
				if not written then
					vim.uv.fs_unlink(partial)
				end
				vim.schedule(function()
					running = running - 1
					if job.done then
						job.done(written)
					end
					start()
				end)
			end)
		end
	end

	return function(args, format, target, done)
		table.insert(waiting, { args = args, format = format, target = target, done = done })
		start()
	end
end

return M
