class NetcdfFortranMpi < Formula
  desc "Fortran libraries and utilities for NetCDF with MPI support"
  homepage "https://www.unidata.ucar.edu/software/netcdf/"
  url "https://github.com/Unidata/netcdf-fortran/archive/refs/tags/v4.6.4.tar.gz"
  sha256 "fc8df99e78cd2aa5ea7b312bce5307b1bea73a118d4860b3b4358971ec376c54"
  license "NetCDF"

  bottle do
    root_url "https://github.com/dgarnier/homebrew-plasma/releases/download/netcdf-fortran-mpi-4.6.4"
    sha256 cellar: :any, arm64_golden_gate: "4998e90dd84da97b177f3d649b9f5ee9c9bf1f33fff02608e2e96ec7e6365b1e"
    sha256 cellar: :any, arm64_sequoia:     "f0bddacf34ec81a53e978c28ebfda2d2c2b55e750003a084d7b500d5e3b1b0be"
    sha256 cellar: :any, x86_64_linux:      "4458757c45c54b4066e44bae917e3789767eb389cb9d4734849eee4ed6711788"
  end

  depends_on "cmake" => :build
  depends_on "gcc" # for gfortran
  depends_on "netcdf-mpi"
  depends_on "open-mpi"

  on_macos do
    depends_on "libaec"
    depends_on "zstd"
  end

  def install
    args = std_cmake_args + %w[-DENABLE_TESTS=OFF -DENABLE_DOXYGEN=OFF]
    args += %w[-DCMAKE_SHARED_LINKER_FLAGS="-Wl,-undefined,dynamic_lookup,-twolevel_namespace"] if OS.mac?

    system "cmake", "-S", ".", "-B", "build_shared", *args, "-DBUILD_SHARED_LIBS=ON"
    system "cmake", "--build", "build_shared"
    system "cmake", "--install", "build_shared"

    system "cmake", "-S", ".", "-B", "build_static", *args, "-DBUILD_SHARED_LIBS=OFF"
    system "cmake", "--build", "build_static"
    lib.install "build_static/fortran/libnetcdff.a"

    libexec.install lib/"libnetcdff.settings"

    # Remove shim paths
    inreplace [bin/"nf-config", lib/"pkgconfig/netcdf-fortran.pc"], Superenv.shims_path/ENV.cc, ENV.cc
  end

  test do
    (testpath/"test.f90").write <<~FORTRAN
      program test
        use netcdf
        integer :: ncid, varid, dimids(2)
        integer :: dat(2,2) = reshape([1, 2, 3, 4], [2, 2])
        call check( nf90_create("test.nc", NF90_CLOBBER, ncid) )
        call check( nf90_def_dim(ncid, "x", 2, dimids(2)) )
        call check( nf90_def_dim(ncid, "y", 2, dimids(1)) )
        call check( nf90_def_var(ncid, "data", NF90_INT, dimids, varid) )
        call check( nf90_enddef(ncid) )
        call check( nf90_put_var(ncid, varid, dat) )
        call check( nf90_close(ncid) )
      contains
        subroutine check(status)
          integer, intent(in) :: status
          if (status /= nf90_noerr) call abort
        end subroutine check
      end program test
    FORTRAN
    system "gfortran", "test.f90", "-L#{lib}", "-I#{include}", "-lnetcdff", "-o", "testf"
    system "mpirun", "-np", "1", "./testf"
  end
end
