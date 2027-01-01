import { DownloadFinale } from "./components/DownloadFinale";
import { ExplodedStory3D } from "./components/ExplodedStory3D";
import { FileBeamSection } from "./components/FileBeamSection";
import { Hero3D } from "./components/Hero3D";
import { HorizontalDecksReel } from "./components/HorizontalDecksReel";
import { KineticStatement } from "./components/KineticStatement";
import { NavBar } from "./components/NavBar";
import { SectionArc } from "./components/SectionArc";
import { Studio3DShowcase } from "./components/Studio3DShowcase";

export function App() {
  return (
    <>
      <NavBar />
      <main>
        <Hero3D />
        <SectionArc from="#f1efe9" to="#07080b" variant="arch" />
        <ExplodedStory3D />
        <SectionArc from="#07080b" to="#f6f5f1" variant="dip" />
        <KineticStatement />
        <Studio3DShowcase />
        <SectionArc from="#f6f5f1" to="#eae7df" variant="wave" />
        <HorizontalDecksReel />
        <SectionArc from="#eae7df" to="#f6f5f1" variant="arch" />
        <FileBeamSection />
        <SectionArc from="#f6f5f1" to="#07080b" variant="angle" />
        <DownloadFinale />
      </main>
    </>
  );
}
