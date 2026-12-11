import { useState } from 'react';
import {
  Check,
  Copy,
  FolderTree,
  KeyRound,
  Layers,
  Monitor,
  Palette,
  ShieldCheck,
  Smartphone,
  Terminal,
} from 'lucide-react';

const PC_COMMANDS = `flutter pub get
flutter analyze
flutter test test/dynamic_license_and_rbac_test.dart
flutter run -d windows
flutter run -d android`;

const MODULE_GROUPS = [
  {
    name: 'Your Shop',
    modules: ['Dashboard', 'Sales & Billing', 'Orders & Tables', 'Inventory & Stock'],
  },
  {
    name: 'Daily Operations',
    modules: ['Purchase', 'Returns & Refunds', 'Cash Register', 'Expenses'],
  },
  {
    name: 'People & Partners',
    modules: ['Customers', 'Credit & Dues', 'Suppliers', 'Employees'],
  },
  {
    name: 'Business Management',
    modules: ['Reports & Analytics', 'Branches', 'Assets', 'Administration'],
  },
];

const ARCHITECTURE_LAYERS = [
  {
    path: 'lib/app/',
    role: 'Bootstrap, Module Registry & Adaptive Windows/Android Shell',
    detail: 'DesktopSidebarRail, WorkspaceTabBar, MobileBottomNav, ModuleLauncher (Ctrl+M), NotificationsDrawer',
  },
  {
    path: 'lib/core/config/',
    role: 'Dynamic License Environment Routing',
    detail: 'Auto-detects LD -> DEV (/dev), LT -> TST (/tst), LP -> PRD (/prd) with isolated SQLCipher DB files',
  },
  {
    path: 'lib/core/theme/',
    role: '8 Preserved Work 1 Theme Presets & Tokens',
    detail: 'Coral Red through Sakura Rose (including Midnight Gold dark) + Windows 11 native title bar tinting',
  },
  {
    path: 'lib/core/security/',
    role: 'Granular Role-Based Access Control (RBAC)',
    detail: 'Owner, Manager, Senior Cashier & Staff module/action guards with Owner lockout protection',
  },
  {
    path: 'lib/core/common/ & database/',
    role: '100% Preserved Work 1 Production Backend Engines',
    detail: 'SQLCipher DB, ControllingEngine, Outbox Sync, ESC/POS Print, Barcode/Scan, Voice/Sherpa, Media & Share',
  },
  {
    path: 'lib/features/<module>/state/',
    role: 'Riverpod State Controllers Across All 16 Modules',
    detail: 'Clean separation between Work 1 *_service.dart data layer, Riverpod state controllers, and adaptive UI screens',
  },
  {
    path: 'lib/features/secret_console/',
    role: 'Preserved OTP-Verified Secret DB Console',
    detail: '10-tap-in-4s brand trigger -> hosting API OTP -> 90s lifecycle-locked 4-tab SQLite Inspector',
  },
];

export default function App() {
  const [copied, setCopied] = useState(false);

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(PC_COMMANDS);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      setCopied(false);
    }
  };

  return (
    <div className="min-h-screen bg-slate-50 text-slate-900">
      <header className="border-b border-slate-200 bg-white">
        <div className="mx-auto flex max-w-6xl items-center justify-between gap-8 px-6 py-4">
          <div className="text-lg font-bold tracking-tight text-slate-900 whitespace-nowrap shrink-0">
            KALLAH POS v2
          </div>
          <nav className="hidden md:flex items-center gap-6 text-sm font-medium text-slate-600">
            <a href="#routing" className="hover:text-slate-900 whitespace-nowrap shrink-0">
              License Routing
            </a>
            <a href="#architecture" className="hover:text-slate-900 whitespace-nowrap shrink-0">
              Folder Structure
            </a>
            <a href="#modules" className="hover:text-slate-900 whitespace-nowrap shrink-0">
              16 Modules
            </a>
            <a href="#run" className="hover:text-slate-900 whitespace-nowrap shrink-0">
              PC Run Guide
            </a>
          </nav>
          <a
            href="#run"
            className="rounded-lg bg-slate-900 px-4 py-2 text-xs font-semibold text-white hover:bg-slate-800 whitespace-nowrap shrink-0"
          >
            Build on PC
          </a>
        </div>
      </header>

      <main className="mx-auto max-w-6xl space-y-10 px-6 py-10">
        <section className="space-y-4">
          <p className="text-xs font-medium text-slate-500">
            Flutter &amp; Dart Codebase · Windows Desktop &amp; Android Mobile · Riverpod Feature-First Architecture
          </p>
          <h1 className="max-w-3xl text-3xl font-bold tracking-tight text-slate-900">
            Ready-to-Push Flutter POS Codebase for Windows &amp; Android
          </h1>
          <p className="max-w-3xl text-sm leading-6 text-slate-600">
            All Flutter project files (pubspec.yaml, lib/, android/, windows/, assets/, test/) are generated at the
            repository root, preserving 100% of Work 1&apos;s SQLCipher &amp; sync backend while introducing Work
            2&apos;s adaptive multi-tab Windows workstation, Android bottom navigation, dynamic LD/LT/LP license
            routing, RBAC matrix, 8 themes, and Secret Console.
          </p>

          <div className="grid grid-cols-1 gap-4 pt-2 sm:grid-cols-2 lg:grid-cols-4">
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <Monitor className="h-5 w-5 text-slate-700" />
              <div className="mt-3 text-sm font-semibold">Windows Workstation</div>
              <p className="mt-1 text-xs leading-5 text-slate-500">
                Collapsible sidebar rail, multi-module tab strip, and Ctrl+M / F2 shortcuts.
              </p>
            </div>
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <Smartphone className="h-5 w-5 text-slate-700" />
              <div className="mt-3 text-sm font-semibold">Android Touch-First</div>
              <p className="mt-1 text-xs leading-5 text-slate-500">
                Thumb-zone bottom nav with 4 customizable shortcuts and categorized module drawer.
              </p>
            </div>
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <ShieldCheck className="h-5 w-5 text-slate-700" />
              <div className="mt-3 text-sm font-semibold">RBAC &amp; Secret Console</div>
              <p className="mt-1 text-xs leading-5 text-slate-500">
                Owner/Manager/Cashier/Staff policy matrix plus 10-tap OTP-verified SQLite inspector.
              </p>
            </div>
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <Palette className="h-5 w-5 text-slate-700" />
              <div className="mt-3 text-sm font-semibold">8 Preserved Themes</div>
              <p className="mt-1 text-xs leading-5 text-slate-500">
                Coral Red through Sakura Rose including dark Midnight Gold, persisted in SQLite.
              </p>
            </div>
          </div>
        </section>

        <section id="routing" className="rounded-xl border border-slate-200 bg-white p-6">
          <div className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <KeyRound className="h-4 w-4 text-slate-700" />
            <span>Dynamic License Environment Routing</span>
          </div>
          <p className="mt-1 text-xs text-slate-500">
            One universal Windows &amp; Android build resolves API endpoints, headers, and local encrypted DB files
            automatically from the license prefix.
          </p>
          <div className="mt-4 grid grid-cols-1 gap-3 md:grid-cols-3">
            {[
              { prefix: 'LD-XXXX-XXXX', env: 'DEV', url: 'https://api.kallah.in/dev', db: 'kallah_pos_dev.db' },
              { prefix: 'LT-XXXX-XXXX', env: 'TST', url: 'https://api.kallah.in/tst', db: 'kallah_pos_tst.db' },
              { prefix: 'LP-XXXX-XXXX', env: 'PRD', url: 'https://api.kallah.in/prd', db: 'Production SQLCipher DB' },
            ].map((row) => (
              <div key={row.env} className="rounded-lg border border-slate-200 bg-slate-50 p-4">
                <div className="font-mono text-sm font-bold text-slate-900">{row.prefix}</div>
                <div className="mt-1 text-xs text-slate-600">
                  {row.env} · X-Kallah-Env: {row.env.toLowerCase()}
                </div>
                <div className="mt-2 font-mono text-xs text-slate-500">{row.url}</div>
                <div className="mt-1 text-xs text-slate-500">Local DB: {row.db}</div>
              </div>
            ))}
          </div>
        </section>

        <section id="architecture" className="rounded-xl border border-slate-200 bg-white p-6">
          <div className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <FolderTree className="h-4 w-4 text-slate-700" />
            <span>Clean Feature-First Folder Structure</span>
          </div>
          <div className="mt-4 divide-y divide-slate-100">
            {ARCHITECTURE_LAYERS.map((layer) => (
              <div key={layer.path} className="grid grid-cols-1 gap-2 py-3 md:grid-cols-12">
                <div className="font-mono text-xs font-semibold text-slate-900 md:col-span-3">
                  {layer.path}
                </div>
                <div className="text-xs font-semibold text-slate-800 md:col-span-4">{layer.role}</div>
                <div className="text-xs text-slate-500 md:col-span-5">{layer.detail}</div>
              </div>
            ))}
          </div>
        </section>

        <section id="modules" className="rounded-xl border border-slate-200 bg-white p-6">
          <div className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <Layers className="h-4 w-4 text-slate-700" />
            <span>All 16 Production Modules Wired</span>
          </div>
          <div className="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {MODULE_GROUPS.map((group) => (
              <div key={group.name} className="rounded-lg border border-slate-200 bg-slate-50 p-4">
                <div className="text-xs font-bold text-slate-900">{group.name}</div>
                <ul className="mt-2 space-y-1.5 text-xs text-slate-600">
                  {group.modules.map((mod) => (
                    <li key={mod}>{mod}</li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
        </section>

        <section id="run" className="rounded-xl border border-slate-200 bg-white p-6">
          <div className="flex items-center justify-between gap-4">
            <div className="flex items-center gap-2 text-sm font-bold text-slate-900">
              <Terminal className="h-4 w-4 text-slate-700" />
              <span>Export to GitHub &amp; Build on Your PC</span>
            </div>
            <button
              type="button"
              onClick={handleCopy}
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-white px-3 py-1.5 text-xs font-medium text-slate-700 hover:bg-slate-50"
            >
              {copied ? <Check className="h-3.5 w-3.5 text-emerald-600" /> : <Copy className="h-3.5 w-3.5" />}
              <span>{copied ? 'Copied' : 'Copy commands'}</span>
            </button>
          </div>
          <pre className="mt-3 overflow-x-auto rounded-lg bg-slate-900 p-4 font-mono text-xs leading-6 text-slate-100">
            {PC_COMMANDS}
          </pre>
        </section>
      </main>
    </div>
  );
}
