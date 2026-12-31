import { useEffect, useState } from "react";
import { CommunitySection } from "./components/CommunitySection";
import { ControllerWorkbench } from "./components/ControllerWorkbench";
import { DownloadAndFaq } from "./components/DownloadAndFaq";
import { Footer } from "./components/Footer";
import { Header } from "./components/Header";
import { HeroBench } from "./components/HeroBench";
import { LatencySection } from "./components/LatencySection";
import { SecurityAndSetup } from "./components/SecurityAndSetup";
import { ShareSection } from "./components/ShareSection";
import { ThemeWall } from "./components/ThemeWall";
import { applyTheme, readInitialTheme, type ThemeMode, type ThemePackId } from "./theme";

export function App() {
  const [theme, setTheme] = useState<{ pack: ThemePackId; mode: ThemeMode }>(
    readInitialTheme
  );

  useEffect(() => {
    applyTheme(theme.pack, theme.mode);
  }, [theme]);

  useEffect(() => {
    const id = window.requestAnimationFrame(() => {
      document.documentElement.classList.remove("no-transition");
    });
    return () => window.cancelAnimationFrame(id);
  }, []);

  const handleChangeTheme = (pack: ThemePackId, mode: ThemeMode) => {
    setTheme({ pack, mode });
  };

  return (
    <>
      <Header pack={theme.pack} mode={theme.mode} onChangeTheme={handleChangeTheme} />
      <main>
        <HeroBench pack={theme.pack} />
        <LatencySection />
        <ControllerWorkbench pack={theme.pack} />
        <ShareSection />
        <ThemeWall pack={theme.pack} mode={theme.mode} onChangeTheme={handleChangeTheme} />
        <CommunitySection />
        <SecurityAndSetup />
        <DownloadAndFaq />
      </main>
      <Footer mode={theme.mode} />
    </>
  );
}
