class Zoltan < Formula
  desc "Parallel partitioning, load balancing and data-management services"
  homepage "https://sandialabs.github.io/Zoltan/"
  url "https://github.com/sandialabs/Zoltan/archive/refs/tags/v3.901.tar.gz"
  sha256 "030c22d9f7532d3076e40cba1f03a63b2ee961d8cc9a35149af4a3684922a910"
  license "BSD-3-Clause"

  livecheck do
    url :stable
    regex(/^v?(\d+(?:\.\d+)+)$/i)
  end

  bottle do
    root_url "https://github.com/dgarnier/homebrew-plasma/releases/download/zoltan-3.901"
    rebuild 1
    sha256 cellar: :any_skip_relocation, arm64_golden_gate: "6853139769c20b8241a03a14159cff10cc38634e7c277ca0cc95f18b2f625d9c"
    sha256 cellar: :any_skip_relocation, arm64_sequoia:     "1abf7ccaa3a8f84ca9d17218dcf39b2d57f38b4e52e9457c49fdfb6b611fe854"
    sha256 cellar: :any_skip_relocation, x86_64_linux:      "ac0de23d760ced09458e6d974a744a0da70fa4ca3c8e3e3d1f1fcedffa4373a9"
  end

  depends_on "open-mpi"

  def install
    # -fPIC so the static library can be linked into shared libraries (PUMI).
    Formula["open-mpi"]
    mkdir "zoltan-build" do
      args = ["--prefix=#{prefix}",
              #              "--enable-f90interface",
              "CC=mpicc",
              "CXX=mpicxx",
              "FC=mpif90",
              "CFLAGS=-fPIC",
              "CXXFLAGS=-fPIC"]
      # for some reason, linux needs -lm and also this is the way
      # to put it in
      args << "--with-libs=-lm" if OS.linux?
      system "../configure", *args

      system "make", "everything"
      system "make", "install"
    end
  end

  test do
    (testpath/"test.c").write <<~C
      #include <mpi.h>
      #include <stdio.h>
      #include <zoltan.h>

      int main(int argc, char **argv) {
        float ver;
        MPI_Init(&argc, &argv);
        if (Zoltan_Initialize(argc, argv, &ver) != ZOLTAN_OK) return 1;
        struct Zoltan_Struct *zz = Zoltan_Create(MPI_COMM_WORLD);
        if (!zz) return 1;
        Zoltan_Destroy(&zz);
        printf("Zoltan %.3f\\n", ver);
        MPI_Finalize();
        return 0;
      }
    C
    comp_args = ["-I#{include}", "-L#{lib}", "-lzoltan"]
    comp_args << "-lm" if OS.linux?
    system "mpicc", "test.c", "-o", "test", *comp_args
    system "mpirun", "-np", "2", "./test"
  end
end
