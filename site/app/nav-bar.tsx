"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";

/** The sticky navigation bar; it takes the dark material while a dark section is under it. */
export function NavBar({ children }: { children: ReactNode }) {
  const ref = useRef<HTMLElement>(null);
  const [overDark, setOverDark] = useState(false);

  useEffect(() => {
    let frame = 0;
    const update = () => {
      frame = 0;
      const line = (ref.current?.offsetHeight ?? 52) / 2;
      const dark = Array.from(document.querySelectorAll(".section--dark")).some((section) => {
        const { top, bottom } = section.getBoundingClientRect();
        return top <= line && bottom >= line;
      });
      setOverDark(dark);
    };
    const schedule = () => { if (!frame) frame = requestAnimationFrame(update); };
    update();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule);
    return () => {
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
      if (frame) cancelAnimationFrame(frame);
    };
  }, []);

  return (
    <nav ref={ref} className={overDark ? "nav nav--dark" : "nav"} aria-label="Main navigation">
      {children}
    </nav>
  );
}
