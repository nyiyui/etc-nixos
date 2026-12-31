{ pkgs, ... }:
{
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    liberation_ttf
    hack-font
    jetbrains-mono
    atkinson-hyperlegible-next
  ];

  fonts.fontconfig.defaultFonts.sansSerif = [ "Atkinson Hyperlegible Next" ];
}
