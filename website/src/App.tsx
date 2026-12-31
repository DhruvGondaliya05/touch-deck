import { DownloadFinale } from "./components/DownloadFinale";
import { ExplodedStory3D } from "./components/ExplodedStory3D";
import { FileBeamSection } from "./components/FileBeamSection";
import { Hero3D } from "./components/Hero3D";
import { HorizontalDecksReel } from "./components/HorizontalDecksReel";
import { KineticStatement } from "./components/KineticStatement";
import { NavBar } from "./components/NavBar";
import { Studio3DShowcase } from "./components/Studio3DShowcase";

export function App() {
  return (
    <>
      <NavBar />
      <main>
        <Hero3D />
        <ExplodedStory3D />
        <KineticStatement />
        <Studio3DShowcase />
        <HorizontalDecksReel />
        <FileBeamSection />
        <DownloadFinale />
      </main>
    </>
  );
}
