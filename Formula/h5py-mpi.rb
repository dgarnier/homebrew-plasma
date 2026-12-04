class H5pyMpi < Formula
  include Language::Python::Virtualenv

  desc "Python bindings for HDF5, using MPI for parallel I/O"
  homepage "https://www.h5py.org/"
  url "https://github.com/h5py/h5py/releases/download/3.16.0/h5py-3.16.0.tar.gz"
  sha256 "a0dbaad796840ccaa67a4c144a0d0c8080073c34c76d5a6941d6818678ef2738"
  revision 1

  bottle do
    root_url "https://github.com/dgarnier/homebrew-plasma/releases/download/h5py-mpi-3.16.0"
    rebuild 3
    sha256 cellar: :any, arm64_tahoe:   "c26ed3caebd75a582941345e01a149432e4cb795891b9c094c7e391766a70943"
    sha256 cellar: :any, arm64_sequoia: "793e9176b8465f2dd02bbd89be6d246acb1c45d7f9ac4100ecbd3002fb380a1e"
    sha256 cellar: :any, arm64_sonoma:  "01d8759b54f142f7d26f2e9c05a6fc615172d24a85bbea4fd35ffe5b33c77c2b"
    sha256               x86_64_linux:  "c47b8284fd454f83095e162c24342d0f3a9b6ad89cf702f593e006b5e66bbed0"
  end

  # alphabetical order
  # Build against homebrew-core's packages without build isolation: an isolated
  # build makes pip compile numpy from source, which on Linux also needs the
  # PyPI patchelf package built from source. Core's cython, setuptools and
  # mpi4py are 3.15-only, so h5py-mpi is built for python@3.15 alone.
  depends_on "cython" => :build
  depends_on "ninja" => :build
  depends_on "python-packaging" => :build
  depends_on "python-setuptools" => :build
  depends_on "hdf5-mpi"
  depends_on "mpi4py" # h5py's MPI build imports mpi4py at runtime
  depends_on "numpy"
  depends_on "open-mpi"
  depends_on "python@3.15"

  # resources for testing
  resource "exceptiongroup" do
    url "https://files.pythonhosted.org/packages/8a/0e/97c33bf5009bdbac74fd2beace167cab3f978feb69cc36f1ef79360d6c4e/exceptiongroup-1.3.1-py3-none-any.whl"
    sha256 "a7a39a3bd276781e98394987d3a5701d0c4edffb633bb7a5144577f82c773598"
  end
  resource "iniconfig" do
    url "https://files.pythonhosted.org/packages/cb/b1/3846dd7f199d53cb17f49cba7e651e9ce294d8497c8c150530ed11865bb8/iniconfig-2.3.0-py3-none-any.whl"
    sha256 "f631c04d2c48c52b84d0d0549c99ff3859c98df65b3101406327ecc7d53fbf12"
  end
  resource "pluggy" do
    url "https://files.pythonhosted.org/packages/54/20/4d324d65cc6d9205fabedc306948156824eb9f0ee1633355a8f7ec5c66bf/pluggy-1.6.0-py3-none-any.whl"
    sha256 "e920276dd6813095e9377c0bc5566d94c932c33b27a3e3945d8389c374dd4746"
  end
  resource "pygments" do
    url "https://files.pythonhosted.org/packages/f4/7e/a72dd26f3b0f4f2bf1dd8923c85f7ceb43172af56d63c7383eb62b332364/pygments-2.20.0-py3-none-any.whl"
    sha256 "81a9e26dd42fd28a23a2d169d86d7ac03b46e2f8b59ed4698fb4785f946d0176"
  end
  resource "pytest" do
    url "https://files.pythonhosted.org/packages/51/39/1f5d8c8877a0fa327db959c19341d4be61660de1ab6b7391f9eb805bcd67/pytest-9.2.0-py3-none-any.whl"
    sha256 "07acdcf88ec174f907dc01af70bf52d49b014bbab03faeeade31c96b18c2e588"
  end
  resource "pytest-mpi" do
    url "https://files.pythonhosted.org/packages/a6/2b/0ed49de84e96ebf771c86a16d88b48c08d291627cfcdce30973f8538c99e/pytest_mpi-0.6-py2.py3-none-any.whl"
    sha256 "1b7e193fb3be31d08c8e4dd7435e8e13e14b17ead6a6fc6aa07a6d3c7145590b"
  end
  resource "typing-extensions" do
    url "https://files.pythonhosted.org/packages/72/94/1a15dd82efb362ac84269196e94cf00f187f7ed21c242792a923cdb1c61f/typing_extensions-4.15.0.tar.gz"
    sha256 "0cea48d173cc12fa28ecabc3b837ea3cf6f38c6d1136f85cbaaf598984861466"
  end

  def install
    hdf5 = Formula["hdf5-mpi"]
    mpi = Formula["open-mpi"]
    ENV["HDF5_MPI"] = "ON"
    ENV["CC"] = mpi.opt_bin/"mpicc"
    ENV["HDF5_DIR"] = hdf5.opt_prefix # h5py reads HDF5_DIR; HDF_DIR was ignored

    # Core's cython lives in its own libexec, not in python@3.15's site-packages.
    ENV.prepend_path "PYTHONPATH", formula_opt_libexec("cython")/Language::Python.site_packages(python3)
    system python3, "-m", "pip", "install", *std_pip_args, "."
  end

  post_install_steps do
    remove "lib/python*.*/site-packages/h5py/**/*.pyc", base: :homebrew_prefix
  end

  test do
    test_packages = %w[exceptiongroup iniconfig pluggy pygments pytest pytest-mpi typing-extensions]
    venv = virtualenv_create(testpath/"venv", python3)
    test_packages.each do |r|
      venv.pip_install resource(r)
    end
    ENV.prepend_path "PATH", testpath/"venv/bin"
    system "mpirun", "-n", "2", "pytest", "--with-mpi", "--pyargs", "h5py"
  end
end
