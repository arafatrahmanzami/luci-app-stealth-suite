-- Syntax-only fallback for hosts with LuaTeX but no standalone luac.
-- loadfile compiles the chunk; it does not execute the LuCI module.
for i = 1, #arg do
        local chunk, err = loadfile(arg[i])
        if not chunk then
                io.stderr:write(arg[i], ": ", tostring(err), "\n")
                os.exit(1)
        end
end
