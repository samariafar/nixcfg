# Claude Desktop (official Linux beta) under pkgs.unstable, next to the other
# GUI apps taken from unstable. Package recipe: ./claude-desktop/package.nix.
final: prev: {
  unstable = prev.unstable // {
    claude-desktop = prev.unstable.callPackage ./claude-desktop/package.nix { };
  };
}
