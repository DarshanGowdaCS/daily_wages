import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { NgIcon, provideIcons } from '@ng-icons/core';
import { switchMap } from 'rxjs';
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
const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const MAX_IMAGE_BYTES = 512 * 1024;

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
  imageFile: File | null = null;
  readonly imagePreview = signal<string | null>(null);
  readonly imageError = signal('');
  private previewObjectUrl: string | null = null;

  constructor() {
    this.load();
  }

  imageUrl(skill: AdminSkill): string | null {
    return skill.hasImage ? this.api.skillImageUrl(skill.id, skill.imageVersion) : null;
  }

  chooseImage(event: Event): void {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0] ?? null;
    input.value = '';
    if (!file) return;
    if (!IMAGE_TYPES.includes(file.type)) {
      this.imageError.set('Choose a JPEG, PNG or WebP image.');
      return;
    }
    if (file.size > MAX_IMAGE_BYTES) {
      this.imageError.set('The image must be 512 KB or smaller.');
      return;
    }
    this.imageError.set('');
    this.imageFile = file;
    this.setPreview(URL.createObjectURL(file), true);
  }

  private setPreview(url: string | null, owned: boolean): void {
    if (this.previewObjectUrl) URL.revokeObjectURL(this.previewObjectUrl);
    this.previewObjectUrl = owned ? url : null;
    this.imagePreview.set(url);
  }

  closeModal(): void {
    this.setPreview(null, false);
    this.imageFile = null;
    this.modalOpen.set(false);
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
    this.imageFile = null;
    this.imageError.set('');
    this.setPreview(null, false);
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
    this.imageFile = null;
    this.imageError.set('');
    this.setPreview(this.imageUrl(skill), false);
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
    if (!this.editing() && !this.imageFile) {
      this.imageError.set('Add an image for this skill.');
      return;
    }
    this.saving.set(true);
    this.error.set('');
    const file = this.imageFile;
    const wasCreate = !this.editing();
    const saved = wasCreate
      ? this.api.createSkill({
          id: this.id.trim(),
          names: payload.names,
          category: payload.category,
          displayOrder: payload.displayOrder,
        })
      : this.api.updateSkill(this.id, payload);
    const request = saved.pipe(
      switchMap((skill) => {
        if (wasCreate) {
          // The skill now exists; a failed upload below is retried as an edit.
          this.editing.set(true);
          this.id = skill.id;
        }
        return file
          ? this.api.uploadSkillImage(skill.id, file).pipe(switchMap(() => [skill]))
          : [skill];
      }),
    );
    request.subscribe({
      next: (skill) => {
        this.saving.set(false);
        this.closeModal();
        this.notice.set(
          skill.mobileSupported
            ? `Saved ${skill.names.en}. It is available to supported mobile builds.`
            : `Saved ${skill.names.en}. This new skill is not yet recognized by the current Flutter model; a mobile release is needed before workers can select it.`,
        );
        this.load();
      },
      error: (error: unknown) => {
        this.saving.set(false);
        if (this.editing() && wasCreate) {
          this.error.set(
            'The skill was created but its image could not be uploaded. Choose the image again and save.',
          );
          this.load();
          return;
        }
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
