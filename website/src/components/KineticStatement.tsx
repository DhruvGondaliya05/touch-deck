import { ScrollText } from "svg-scroll-draw/react";

export function KineticStatement() {
  return (
    <section className="statement-band">
      <div className="wrap statement-wrap">
        <ScrollText
          as="h2"
          className="statement-text"
          split="words"
          stagger={0.04}
          easing="ease-out"
          from={{ opacity: 0.25, y: 16 }}
          trigger={{ start: "top 92%", end: "center 68%" }}
          once
        >
          Six controllers. One private link. Zero cloud.
        </ScrollText>
        <p className="statement-sub">
          Tap, draw, orbit, or press on the phone below — watch Windows react live.
        </p>
      </div>
    </section>
  );
}
