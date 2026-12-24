import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { NgIcon, provideIcons } from '@ng-icons/core';
import {
  lucideAlertCircle,
  lucideCheck,
  lucidePlus,
  lucideRefreshCw,
  lucideSearch,
  lucideX,
} from '@ng-icons/lucide';
import { AdminApi, AdminSkill, PageResult } from '../core/admin-api';
import { AuthService } from '../core/auth.service';

const emptyNames = () => ({ en: '', hi: '', kn: '', ta: '', te: '' });

@Component({
  selector: 'app-skills-page',
  imports: [FormsModule, NgIcon],
  providers: [
    provideIcons({
      lucideAlertCircle,
      lucideCheck,
      lucidePlus,
      lucideRefreshCw,
      lucideSearch,
      lucideX,
    }),
  ],
  templateUrl: './skills-page.html',
  styleUrl: './skills-page.css',
})
export class SkillsPage {
  private readonly api = inject(AdminApi);
  private readonly auth = inject(AuthService);
  readonly canWrite = computed(() => {
    const user = this.auth.user();
    return user?.role === 'super_admin' || !!user?.permissions.includes('skills.write');
  });
  readonly result = signal<PageResult<AdminSkill> | null>(null);
  readonly loading = signal(true);
  readonly saving = signal(false);
  readonly search = signal('');
  readonly error = signal('');
  readonly notice = signal('');
  readonly modalOpen = signal(false);
  readonly editing = signal(false);
  readonly pageIndex = signal(0);
  readonly cursors = signal<Array<string | undefined>>([undefined]);
  id = '';
  category = 'trades';
  displayOrder = 0;
  isActive = true;
  names = emptyNames();

  constructor() {
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set('');
    this.api
      .list<AdminSkill>('skills', {
        search: this.search().trim() || undefined,
        cursor: this.cursors()[this.pageIndex()],
      })
      .subscribe({
        next: (result) => {
          this.result.set(result);
          this.loading.set(false);
        },
        error: (error: unknown) => {
          this.result.set(null);
          this.error.set(
            error instanceof HttpErrorResponse && error.status === 0
              ? 'The skills API is unavailable. No sample catalog is displayed.'
              : 'The skills catalog could not be loaded. Check your access and try again.',
          );
          this.loading.set(false);
        },
      });
  }

  searchNow(): void {
    this.pageIndex.set(0);
    this.cursors.set([undefined]);
    this.load();
  }

  openCreate(): void {
    this.editing.set(false);
    this.id = '';
    this.category = 'trades';
    this.displayOrder = (this.result()?.items.length ?? 0) * 10 + 10;
    this.isActive = true;
    this.names = emptyNames();
    this.modalOpen.set(true);
    this.error.set('');
  }

  openEdit(skill: AdminSkill): void {
    this.editing.set(true);
    this.id = skill.id;
    this.category = skill.category;
    this.displayOrder = skill.displayOrder;
    this.isActive = skill.isActive;
    this.names = { ...emptyNames(), ...skill.names };
    this.modalOpen.set(true);
    this.error.set('');
  }

  save(): void {
    if (this.saving()) return;
    const payload = {
      names: {
        en: this.names.en.trim(),
        hi: this.names.hi.trim(),
        kn: this.names.kn.trim(),
        ta: this.names.ta.trim(),
        te: this.names.te.trim(),
      },
      category: this.category.trim(),
      displayOrder: Number(this.displayOrder),
      isActive: this.isActive,
    };
    if (
      !payload.names.en ||
      !payload.names.hi ||
      !payload.names.kn ||
      !payload.names.ta ||
      !payload.names.te ||
      !/^[a-z][a-z0-9_]{1,39}$/.test(payload.category) ||
      !Number.isInteger(payload.displayOrder) ||
      payload.displayOrder < 0 ||
      payload.displayOrder > 9999
    ) {
      this.error.set(
        'Complete all five translations, enter a valid category, and use a display order from 0 to 9999.',
      );
      return;
    }
    this.saving.set(true);
    this.error.set('');
    const request = this.editing()
      ? this.api.updateSkill(this.id, payload)
      : this.api.createSkill({
          id: this.id.trim(),
          names: payload.names,
          category: payload.category,
          displayOrder: payload.displayOrder,
        });
    request.subscribe({
      next: (skill) => {
        this.saving.set(false);
        this.modalOpen.set(false);
        this.notice.set(
          skill.mobileSupported
            ? `Saved ${skill.names.en}. It is available to supported mobile builds.`
            : `Saved ${skill.names.en}. This new skill is not yet recognized by the current Flutter model; a mobile release is needed before workers can select it.`,
        );
        this.load();
      },
      error: (error: unknown) => {
        this.saving.set(false);
        this.error.set(
          error instanceof HttpErrorResponse && error.status === 409
            ? 'That skill ID already exists. Choose a unique ID.'
            : error instanceof HttpErrorResponse && error.status === 403
              ? 'Your administrator role cannot modify the skills catalog.'
              : 'The skill could not be saved. Check the values and try again.',
        );
      },
    });
  }

  next(): void {
    const cursor = this.result()?.nextCursor;
    if (cursor == null) return;
    const index = this.pageIndex() + 1;
    this.cursors.set([...this.cursors().slice(0, index), cursor]);
    this.pageIndex.set(index);
    this.load();
  }

  previous(): void {
    if (this.pageIndex() === 0) return;
    this.pageIndex.update((value) => value - 1);
    this.load();
  }

  dismissNotice(): void {
    this.notice.set('');
  }
}
