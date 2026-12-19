import type { Metadata } from 'next';
import './globals.css';
import '@fontsource-variable/space-grotesk';
import '@fontsource/ibm-plex-sans/400.css';
import '@fontsource/ibm-plex-sans/500.css';
import '@fontsource/ibm-plex-sans/600.css';
import '@fontsource/ibm-plex-mono/400.css';
import '@fontsource/ibm-plex-mono/500.css';
import { Nav } from '@/components/Nav';

export const metadata: Metadata = {
  title: 'DevDojo',
  description: 'The hands-on engineering dojo — 21 courses from Kubernetes to databases to AI. Read the guide, do the work in your terminal, capture the flag.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <div className="aurora" aria-hidden="true" />
        <div className="gridlines" aria-hidden="true">
          <span />
        </div>
        <Nav />
        <main className="relative z-10 mx-auto max-w-7xl px-5 pb-28 pt-10 sm:px-8">{children}</main>
      </body>
    </html>
  );
}
