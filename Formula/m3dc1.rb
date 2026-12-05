class M3dc1 < Formula
  desc "Extended-MHD code for fusion plasmas (M3D-C1)"
  homepage "https://sites.google.com/pppl.gov/m3d-c1"
  # No tagged releases; pin a master commit (see README for the bump procedure).
  url "https://github.com/PrincetonUniversity/M3DC1/archive/8edcfc46aa6ab7d09ea9726b2c6040946c3e3e3e.tar.gz"
  version "1.17.dev20261203"
  sha256 "52597e41fa4d0ed3bd0141c1ebb0eacc580ab95c6dd8fc12b7ec6a7135ae9b9e"
  license "BSD-3-Clause"

  livecheck do
    skip "no tagged upstream releases; pinned to a master commit"
  end

  bottle do
    root_url "https://github.com/dgarnier/homebrew-plasma/releases/download/m3dc1-1.16.dev20260708_2"
    sha256 cellar: :any, arm64_golden_gate: "1350f7fa4e267a8756bc8e73071cc78278f5ade42a9c241920b14662378a6742"
    sha256 cellar: :any, arm64_sequoia:     "51b94f7b7ccecb53d295c1cb6f9ec6b80d46073ca7da4ed07c574ef68c97e991"
    sha256 cellar: :any, x86_64_linux:      "93bbf336d035d468162e63c9271ca73e9b441d978b4af7eb7a904c7c54e1c718"
  end

  # Build with the standard environment rather than superenv. This formula
  # depends on BOTH petsc kegs, and superenv injects a -I/-L for every
  # dependency in (alphabetical) dependency order -- so petsc-complex-m3dc1
  # comes first and its petscconf.h (PETSC_USE_COMPLEX) and libpetsc win for
  # the *real* build too, silently producing NaN. Each CMake build below finds
  # its own PETSc through PETSC_DIR (pkg-config), and both petsc kegs are
  # keg-only so neither is in HOMEBREW_PREFIX, so with :std each variant sees
  # only its own PETSc.
  env :std

  depends_on "cmake" => :build
  depends_on "pkgconf" => :build
  depends_on "dgarnier/plasma/netcdf-fortran-mpi"
  depends_on "dgarnier/plasma/netcdf-mpi"
  depends_on "dgarnier/plasma/petsc-complex-m3dc1"
  depends_on "dgarnier/plasma/petsc-m3dc1"
  depends_on "dgarnier/plasma/pumi"
  depends_on "dgarnier/plasma/zoltan"
  depends_on "fftw"
  depends_on "gcc"
  depends_on "gsl"
  depends_on "hdf5-mpi"
  depends_on "metis"
  depends_on "open-mpi"

  on_linux do
    depends_on "openblas"
  end

  # The source tree has both m3dc1_scorec/cmake/FindPETSc.cmake (the module
  # the CMake build uses) and a legacy FindPetsc.cmake. On a case-insensitive
  # filesystem (macOS) the legacy file is extracted second and overwrites the
  # real one, so fetch the real module separately. Keep the commit in step
  # with `url`.
  resource "FindPETSc.cmake" do
    url "https://raw.githubusercontent.com/PrincetonUniversity/M3DC1/8edcfc46aa6ab7d09ea9726b2c6040946c3e3e3e/m3dc1_scorec/cmake/FindPETSc.cmake"
    sha256 "cb0fdacbc5a2ddd5e9fd88bd10735448013152a7947c2b5819ed62f677d2bed1"
  end

  def install
    # m3dc1_scorec/cmake also holds legacy find modules from the old
    # standalone m3dc1_scorec build (FindLapack.cmake, FindHdf5.cmake, ...).
    # On a case-insensitive filesystem find_package(LAPACK)/find_package(HDF5)
    # pick those up instead of CMake's own modules and fail. The CMake build
    # needs none of them except FindPETSc, which goes in the top-level cmake/
    # directory (searched first) from the resource above.
    rm Dir["m3dc1_scorec/cmake/Find*.cmake"]
    resource("FindPETSc.cmake").stage { (buildpath/"cmake").install "FindPETSc.cmake" }

    # The static variable_list's exit-time destructor aborts with libc++
    # (every run would end in SIGTRAP after a successful solve). Leak the
    # singleton instead; the OS reclaims the memory at process exit.
    inreplace "unstructured/read_namelist.cpp",
              "static variable_list variables;",
              "static variable_list& variables = *new variable_list();"

    prefix_path = %w[
      dgarnier/plasma/pumi dgarnier/plasma/zoltan dgarnier/plasma/netcdf-mpi
      dgarnier/plasma/netcdf-fortran-mpi hdf5-mpi fftw gsl metis
    ].map { |f| formula_opt_prefix(f) }
    prefix_path << formula_opt_prefix("openblas") if OS.linux?

    args = %W[
      -DCMAKE_C_COMPILER=mpicc
      -DCMAKE_CXX_COMPILER=mpicxx
      -DCMAKE_Fortran_COMPILER=mpif90
      -DCMAKE_PREFIX_PATH=#{prefix_path.join(";")}
    ]
    # Pin the BLAS/LAPACK vendor. Left to search, FindBLAS on the macos-15
    # runner linked keg-only openblas (an indirect dependency) instead of
    # Accelerate.
    bla_vendor = OS.mac? ? "Apple" : "OpenBLAS"
    args << "-DBLA_VENDOR=#{bla_vendor}"

    petsc_real = Formula["dgarnier/plasma/petsc-m3dc1"]
    petsc_cplx = Formula["dgarnier/plasma/petsc-complex-m3dc1"]

    # Upstream's CMake build makes one solver per configuration, named the way
    # its makefile names them (the options are those of upstream's CI matrix).
    # The same variant set as the old `make all`-style build, minus the OpenMP
    # and particle-in-cell builds. All 3D builds use MAX_PTS=125 (hardcoded in
    # unstructured/CMakeLists.txt, and the makefile's 3D default).
    variants = {
      "m3dc1_2d"         => [petsc_real, []],
      "m3dc1_2d_complex" => [petsc_cplx, ["-DM3DC1_ENABLE_COMPLEX=ON"]],
      "m3dc1_3d"         => [petsc_real, ["-DM3DC1_ENABLE_3D=ON"]],
      "m3dc1_3d_st"      => [petsc_real, ["-DM3DC1_ENABLE_3D=ON", "-DM3DC1_ENABLE_ST=ON"]],
    }
    variants.each do |exe, (petsc, variant_args)|
      build = "build-#{exe}"
      # FindPETSc reads PETSc.pc from PETSC_DIR, so each build gets the PETSc
      # of its scalar type. The PETSC_VERSION define is derived from it as
      # major*10+minor (56 for 3.26); every guard in the source is a lower
      # bound (>= 36/39), so that is fine.
      variant_args += ["-DPETSC_DIR=#{petsc.opt_prefix}"]
      # The executables are installed straight from the build tree, so they
      # keep CMake's build RPATH: the lib directories of the dependencies it
      # links by full path (pumi, hdf5, ...), all opt paths; m3dc1_scorec is
      # a static archive, so no build directory appears in it. On Linux two
      # more are needed, or the loader cannot find them: PETSc, which
      # PETSc.pc links as -L/-lpetsc (recording only its bare SONAME), and the
      # gfortran runtime, which the compiler driver links implicitly. macOS
      # records absolute install names and needs nothing extra.
      if OS.linux?
        build_rpath = [petsc.opt_lib, "#{formula_opt_lib("gcc")}/gcc/current"]
        variant_args << "-DCMAKE_BUILD_RPATH=#{build_rpath.join(";")}"
      end
      system "cmake", "-S", ".", "-B", build, *args, *variant_args, *std_cmake_args
      system "cmake", "--build", build
      bin.install "#{build}/unstructured/#{exe}"
      # DEBUG (temporary)
      (prefix/"diag").mkpath
      cp "#{build}/unstructured/CMakeFiles/#{exe}.dir/link.txt", prefix/"diag/#{exe}.link.txt"
      cp "#{build}/m3dc1_scorec/CMakeFiles/m3dc1_scorec.dir/flags.make", prefix/"diag/#{exe}.scorec_flags.make"
      cp "#{build}/CMakeCache.txt", prefix/"diag/#{exe}.CMakeCache.txt"
      (prefix/"diag/#{exe}.env").write ENV.to_h.sort.map { |k, v| "#{k}=#{v}" }.join("\n")
    end

    # Helper programs, from the 2D real build. Upstream's install() rules also
    # cover create_smb and split_smb, but they are left out: split_smb
    # partitions with Zoltan's ParMETIS method and our Zoltan has no ParMETIS
    # (it aborts with "Zoltan was compiled without ParMETIS"), and create_smb
    # needs a seed.smb that is not distributed. test_region is a unit test.
    bin.install "build-m3dc1_2d/unstructured/a2cc",
                "build-m3dc1_2d/unstructured/mackenbach_profiles",
                "build-m3dc1_2d/m3dc1_scorec/check_smb",
                "build-m3dc1_2d/m3dc1_scorec/show_meshcount",
                "build-m3dc1_2d/m3dc1_scorec/vtk_order"

    cd "unstructured" do
      bin.install Dir["sbin/*.sh"]

      pkgshare.install "templates", "tutorials", "idl", "regtest",
                       "device_data", "release_version"
    end
  end

  def caveats
    <<~EOS
      Mesh generation and partitioning are NOT included: m3dc1_meshgen needs
      the commercial Simmetrix SimModSuite. Upstream now publishes create_smb
      and split_smb, but they are not installed: split_smb partitions with
      Zoltan's ParMETIS method and this tap's Zoltan is built without ParMETIS
      (its license forbids redistribution), and create_smb needs a seed mesh
      that is not distributed. The generic PUMI utilities (mkmodel, split,
      zsplit) cannot substitute -- they do not understand M3D-C1's analytic
      model files ("gmi failed: model file extension not registered").

      Use the pre-partitioned sample meshes that ship in
        #{opt_pkgshare}/regtest
      running with #ranks == #part<rank>.smb files (e.g. KPRAD_2D/mesh has 48
      parts, so `mpirun -np 48`; the base/ directory holds a single serial
      part for -np 1). For new geometries, generate and split the mesh on an
      HPC system with a full M3D-C1 installation (e.g. PPPL, NERSC) and copy
      the part files here.

      Installed solvers:
        m3dc1_2d           2D nonlinear (real)
        m3dc1_2d_complex   2D linear stability / single toroidal mode (complex)
        m3dc1_3d           3D nonlinear (real)
        m3dc1_3d_st        3D stellarator (real)
      plus a2cc, mackenbach_profiles, and the mesh inspection tools check_smb,
      show_meshcount and vtk_order.

      The real and complex builds link petsc-m3dc1 and petsc-complex-m3dc1
      respectively; both are keg-only, so they coexist and all four solvers are
      available at once. Both include the parallel direct solvers (MUMPS and
      SuperLU_DIST, with Scotch/PT-Scotch orderings), so M3D-C1's stock solver
      settings and options files work as upstream intends -- including the 3D
      per-plane LU in options_bjacobi. Switch solver with:
        -pc_factor_mat_solver_type superlu_dist   (M3D-C1's 2D default)
        -pc_factor_mat_solver_type mumps

      The complex build requires linear=1 and nplanes=1 in C1input.
    EOS
  end

  test do
    # DEBUG (temporary)
    Dir[prefix/"diag/*"].each do |f|
      next if f.end_with?("CMakeCache.txt")

      puts "=== #{f}", File.read(f)
    end
    Dir[prefix/"diag/*CMakeCache.txt"].each do |f|
      puts "=== #{f}", File.readlines(f).grep(/PETSC|BLAS|LAPACK|HDF5_.*LIBRAR|CMAKE_.*FLAGS/i).join
    end
    puts (bin/"m3dc1_2d_complex").dynamically_linked_libraries if OS.mac?
    # Single-rank runs: the base meshes are one serial part (part0.smb), and
    # for 2D (nplanes=1) #ranks must equal #mesh parts. Launching -np N>1
    # against a single part deadlocks in PUMI's pcu_group_open collective
    # barrier (ranks 1..N-1 have no part<rank>.smb).
    regtest = pkgshare/"regtest"

    # Check the physics, not just that something ran. M3D-C1 exits 0 and still
    # writes a stub C1.h5 when the solve diverges, so "it produced a file" is
    # not evidence of a working build.
    #
    # This matters: linking the wrong-scalar-type PETSc (which superenv did
    # before `env :std`) silently turns every solve into NaN while the run
    # still looks superficially fine. Assert on the failure text M3D-C1 prints
    # ("Error: solution is NaN", then "Stopped at 11" rather than 0), and on a
    # plausible output size -- a healthy run writes a C1.h5 of a few hundred
    # KB, a diverged one ~195 bytes.
    check_run = lambda do |dir, output|
      refute_match "solution is NaN", output
      refute_match "does not support matrix type", output
      assert_match(/Stopped at\s+0\b/, output)
      assert_path_exists dir/"C1.h5"
      assert_operator (dir/"C1.h5").size, :>, 100_000
    end

    # Real: upstream's KPRAD_2D regression test, run in full (5 time steps,
    # well under a minute on one rank) and checked against upstream's
    # reference energies the way its regtest/compare.py does: every column
    # except etot within a relative 1e-3 (the reference was made on 48 ranks).
    # Each run uses M3D-C1's own default solver path (KSPPREONLY + PCLU +
    # superlu_dist, hardcoded in m3dc1_scorec's m3dc1_matrix.cc).
    dir = testpath/"KPRAD_2D"
    dir.mkpath
    cp_r Dir[regtest/"KPRAD_2D/base/*"], dir
    # m3dc1_scorec expands mesh_filename "part.smb" to part<rank>.smb.
    cp dir/"analytic-2K0.smb", dir/"part0.smb"
    assert_match "check_smb: completed", shell_output("mpirun -np 1 #{bin}/check_smb #{dir}/part.smb 2>&1")
    output = Dir.chdir(dir) { shell_output("mpirun -np 1 #{bin}/m3dc1_2d -options_left no 2>&1") }
    check_run.call(dir, output)
    reference = (regtest/"KPRAD_2D/base/C1ke").read.lines.map { |l| l.split.map(&:to_f) }
    result = (dir/"C1ke").read.lines.map { |l| l.split.map(&:to_f) }
    assert_equal reference.length, result.length
    reference.zip(result).each do |ref, res|
      assert_equal ref.length, res.length
      ref[0...-1].zip(res[0...-1]).each do |x, y|
        if x.zero?
          assert_equal 0.0, y
        else
          assert_in_delta 0.0, (x - y) / x, 1e-3, "C1ke step #{ref[0].to_i}: #{y} vs reference #{x}"
        end
      end
    end

    # Complex: a single time step of the same case in linear mode (the complex
    # build refuses to run unless linear=1 and nplanes=1). Upstream's complex
    # regression test (RMP) takes minutes on one rank, too long here.
    dir = testpath/"KPRAD_2D_complex"
    dir.mkpath
    cp_r Dir[regtest/"KPRAD_2D/base/*"], dir
    cp dir/"analytic-2K0.smb", dir/"part0.smb"
    inreplace dir/"C1input", /ntimemax\s*=\s*\d+/, "ntimemax = 1"
    inreplace dir/"C1input", /linear\s*=\s*0/, "linear = 1"
    output = Dir.chdir(dir) { shell_output("mpirun -np 1 #{bin}/m3dc1_2d_complex -options_left no 2>&1") }
    check_run.call(dir, output)
  end
end
