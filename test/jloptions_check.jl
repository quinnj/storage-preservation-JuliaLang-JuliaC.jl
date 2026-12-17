function @main(ARGS)
    opts = Base.JLOptions()
    println(Core.stdout, "handle_signals=", opts.handle_signals)
    println(Core.stdout, "nthreads=", opts.nthreads)
    println(Core.stdout, "nthreadpools=", opts.nthreadpools)
    println(Core.stdout, "heap_size_hint=", Int(opts.heap_size_hint))
    if hasfield(Base.JLOptions, :heap_target_increment)
        println(Core.stdout, "heap_target_increment=", Int(opts.heap_target_increment))
    end
    return 0
end
