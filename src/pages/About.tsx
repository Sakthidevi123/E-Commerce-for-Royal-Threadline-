import { SEO } from "@/components/common/SEO";

export default function About() {
  return (
    <div className="container-page py-16 max-w-3xl">
      <SEO title="About Us" description="Learn about Royal Threadline — where style meets royalty." />
      <h1 className="section-heading mb-6">About Royal Threadline</h1>
      <div className="prose prose-sm max-w-none text-muted-foreground space-y-4">
        <p>
          Royal Threadline was born from a simple belief: every football fan deserves to wear their
          nation's colors with pride, comfort, and quality that lasts. We're a jersey-first brand built
          for true fans who live and breathe the game.
        </p>
        <p>
          Every jersey in our collection is chosen for its fit, fabric, and fidelity to team colors —
          because when you wear your nation, you're not just wearing a shirt, you're wearing a story.
        </p>
        <p>
          From matchday mornings to weekend kickabouts, Royal Threadline is here to make sure you look
          and feel like royalty, every time you step out.
        </p>
      </div>
    </div>
  );
}
