  function safeNext() {
    const requested = new URLSearchParams(location.search).get('next') || '/admin/dashboard.html';
    let safe = '/admin/dashboard.html';
    try {
      const target = new URL(requested, location.origin);
      // URL parsing normalizes dot segments before this check, preventing
      // /admin/../../... paths from escaping the admin route namespace.
      if (target.origin === location.origin &&
          target.pathname.startsWith('/admin/') &&
          !target.pathname.includes('\\\\') &&
          !/[\r\n]/.test(requested)) {
        safe = target.pathname + target.search + target.hash;
      }
    } catch (_) {
      // Invalid or cross-origin destinations fall back to the admin dashboard.
    }
    $('mfa-back').href = safe.includes('/admin/super-admin')
      ? '/admin/super-admin-login.html' : '/admin/login.html';
    return safe;
  }
}