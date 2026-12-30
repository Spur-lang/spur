class Spur < Formula
  desc "SPUR systems programming language compiler, verifier, and LSP server"
  homepage "https://spur-lang.org"
  version "0.1.0"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/Spur-lang/spur/releases/download/v#{version}/spur-#{version}-macos-arm64.tar.gz"
      sha256 "REPLACE_WITH_MACOS_ARM64_SHA256"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/Spur-lang/spur/releases/download/v#{version}/spur-#{version}-linux-x86_64.tar.gz"
      sha256 "REPLACE_WITH_LINUX_X86_64_SHA256"
    end

    on_arm do
      url "https://github.com/Spur-lang/spur/releases/download/v#{version}/spur-#{version}-linux-arm64.tar.gz"
      sha256 "REPLACE_WITH_LINUX_ARM64_SHA256"
    end
  end

  def install
    libexec.install Dir["*"]

    bin.install_symlink libexec/"bin/spur"
    bin.install_symlink libexec/"bin/spur" => "spur3"

    (bin/"spur-lsp").write <<~SH
      #!/bin/sh
      exec "#{libexec}/bin/spur" lsp "$@"
    SH
    chmod 0755, bin/"spur-lsp"
  end

  def caveats
    <<~EOS
      Native builds (`spur build`, `spur test --native`, and `spur bindgen`) require Clang:
        - macOS: install Xcode Command Line Tools (`xcode-select --install`)
        - Linux: install `clang` and `lld` via your distribution package manager

      `spur check`, `spur fmt`, `spur run`, `spur prove`, `spur lsp`, and `spur test --vm`
      work with zero external toolchain dependencies.
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/spur --version")
    (testpath/"hello.spur").write <<~SPUR
      function answer() returns Int
      do
        return 42
      end
    SPUR
    system bin/"spur", "check", testpath/"hello.spur"
  end
end
