-- Windows only (scripts/test.sh loads this through LUA_INIT under Git Bash). The tests write
-- their shell commands for a POSIX shell (mkdir -p, touch -t, cp -R, single quotes); on Windows
-- os.execute and io.popen hand the text to cmd.exe, which reads it differently and leaves
-- folders named "-p" in the repo. Here each command is written to a file and run by sh.
if package.config:sub(1, 1) ~= "\\" then return end

local realExecute, realPopen = os.execute, io.popen
local count = 0

local function script(cmd)
    count = count + 1
    local dir = os.getenv("TEMP") or os.getenv("TMP") or "."
    local path = string.format("%s/pe-sh-%d-%d-%d.sh", dir, os.time(), math.floor(os.clock() * 1000), count)
    local f = assert(io.open(path, "wb"))
    f:write(cmd, "\n")
    f:close()
    return path
end

os.execute = function(cmd)
    if cmd == nil then return realExecute() end
    local path = script(cmd)
    local a, b, c = realExecute('sh "' .. path .. '"')
    os.remove(path)
    return a, b, c
end

io.popen = function(cmd, mode)
    -- The file stays until the reader is done; the system's temp folder is cleared by the system.
    return realPopen('sh "' .. script(cmd) .. '"', mode)
end
