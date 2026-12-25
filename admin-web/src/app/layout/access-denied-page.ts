import { Component } from '@angular/core';
import { RouterLink } from '@angular/router';

@Component({
  selector: 'app-access-denied-page',
  imports: [RouterLink],
  template: '<main class="denied"><div aria-hidden="true">403</div><h1>Access restricted</h1><p>Your administrator role does not have permission to open this area.</p><a routerLink="/dashboard">Return to overview</a></main>',
  styles: [`.denied{display:grid;min-height:65vh;align-content:center;justify-items:center;text-align:center}.denied div{color:#d5e3f7;font-size:72px;font-weight:800;letter-spacing:-5px}.denied h1{margin:8px 0;color:#26364a;font-size:23px}.denied p{max-width:360px;color:#788596;font-size:13px;line-height:1.6}.denied a{margin-top:12px;color:#2864d8;font-size:12px;font-weight:700;text-decoration:none}`],
})
export class AccessDeniedPage {}
