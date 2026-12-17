# Tests for `--quiet`: a successful build must print nothing and exit 0, while a
# failing build must still surface the underlying error output (including the
# `--trim` verifier errors) so failures are never silently swallowed.

# Run the juliac CLI in a subprocess, capturing stdout, stderr and exit code.
function run_juliac_capture(args::Vector{String}; dir=nothing)
    cmd = `$(Base.julia_cmd()) --startup-file=no --history-file=no --project=$(ROOT) -m JuliaC $args`
    cmd = ignorestatus(dir === nothing ? cmd : Cmd(cmd; dir=dir))
    out, err = IOBuffer(), IOBuffer()
    p = run(pipeline(cmd; stdout=out, stderr=err))
    return (; code=p.exitcode, out=String(take!(out)), err=String(take!(err)))
end

@testset "Quiet mode" begin
    # Warm up package precompilation so the build subprocesses below don't emit
    # "Precompiling packages..." to stderr and trip the silence assertions.
    run(pipeline(`$(Base.julia_cmd()) --startup-file=no --history-file=no --project=$(ROOT) -e "using JuliaC"`;
                 stdout=devnull, stderr=devnull))

    @testset "successful build is silent and exits 0" begin
        outdir = mktempdir()
        exename = "app_quiet"
        result = run_juliac_capture(String[
            "--output-exe", exename,
            "--trim=safe",
            TEST_PROJ,
            "--bundle", outdir,
            "--quiet",
        ])
        @test result.code == 0
        @test isempty(result.out)
        @test isempty(result.err)

        # The build should still have produced a working executable.
        actual_exe = Sys.iswindows() ? joinpath(outdir, "bin", exename * ".exe") : joinpath(outdir, "bin", exename)
        @test isfile(actual_exe)
        @test occursin("Fast compilation test!", read(`$actual_exe`, String))
    end

    @testset "manifest-less project build is silent" begin
        # TrimmabilityProject ships only a Project.toml (no Manifest.toml). Bundling
        # must gather from the instantiated project copy (which has a resolved
        # manifest), not the original — otherwise PackageCompiler's
        # "without a preexisting manifest" @warn leaks to stderr in quiet mode.
        outdir = mktempdir()
        exename = "trim_quiet"
        result = run_juliac_capture(String[
            "--output-exe", exename,
            "--trim=safe",
            abspath(joinpath(@__DIR__, "TrimmabilityProject")),
            "--bundle", outdir,
            "--quiet",
        ])
        @test result.code == 0
        @test isempty(result.out)
        @test isempty(result.err)

        actual_exe = Sys.iswindows() ? joinpath(outdir, "bin", exename * ".exe") : joinpath(outdir, "bin", exename)
        @test isfile(actual_exe)
    end

    @testset "build errors are still reported" begin
        outdir = mktempdir()
        # `untrimmable.jl` performs a dynamic dispatch the `--trim` verifier
        # cannot resolve, so the build is expected to fail.
        result = run_juliac_capture(String[
            "--output-exe", "app_quiet_err",
            "--trim=safe",
            joinpath(@__DIR__, "untrimmable.jl"),
            "--project", TEST_PROJ,
            "--bundle", outdir,
            "--quiet",
        ])
        @test result.code != 0

        # Even in quiet mode the underlying `--trim` errors and the failure
        # summary must reach the user.
        combined = result.out * result.err
        @test occursin("unresolved call", combined)
        @test occursin("Trim verify finished", combined)
        @test occursin("Failed to compile", combined)
    end
end

@testset "Verification without linking" begin
    for mode in (nothing, "no", "unsafe", "unsafe-warn")
        img = JuliaC.ImageRecipe(; file=TEST_SRC, trim_mode=mode, verify_only=true)
        @test_throws "--verify-only requires --trim=safe" JuliaC.compile_products(img)
    end
    img = JuliaC.ImageRecipe(; file=TEST_SRC, trim_mode="safe", verify_only=true, export_abi="abi.json")
    @test_throws "--verify-only cannot write" JuliaC.compile_products(img)
    mktempdir() do dir
        opts = ["--project", TEST_PROJ, "--output-exe", "check_app",
                "--trim=safe", "--verify-only", "--quiet", "--bundle", dir]
        good = run_juliac_capture([opts; TEST_SRC]; dir)
        @test good.code == 0
        @test isempty(good.out * good.err)
        @test isempty(readdir(dir))
        bad = run_juliac_capture([opts; joinpath(@__DIR__, "untrimmable.jl")]; dir)
        @test bad.code != 0
        @test occursin("unresolved call", bad.out * bad.err)
        @test isempty(readdir(dir))

        early = joinpath(dir, "exit.jl")
        write(early, "exit(0)")
        @test run_juliac_capture([opts; early]; dir).code != 0
    end
end
