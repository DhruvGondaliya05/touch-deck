import { ScrollText } from "svg-scroll-draw/react";

export function KineticStatement() {
  return (
    <section className="statement-band">
      <div className="wrap">
        <ScrollText
          as="h2"
          className="statement-text"
          split="words"
          stagger={0.05}
          easing="ease-out"
          from={{ opacity: 0.14, y: 26 }}
          trigger={{ start: "top 88%", end: "center 52%" }}
          once
        >
          Six tactile controllers, one encrypted link, zero subscriptions or cloud relays.
        </ScrollText>
      </div>
    </section>
  );
}
