(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const sb = window.sb;
  let user = null;
  let stream = null;
  let detector = null;
  let scanTimer = null;
  let submitting = false;

  function message(text, kind) {
    const node = $('attendance-message');
    node.textContent = text || '';
    node.className = 'attendance-status' + (kind ? ' ' + kind : '');
  }

  function stopCamera() {
    if (scanTimer) window.clearTimeout(scanTimer);
    scanTimer = null;
    if (stream) stream.getTracks().forEach((track) => track.stop());
    stream = null;
    $('camera-preview').srcObject = null;
    $('camera-preview').hidden = true;
    $('stop-camera').hidden = true;
    $('start-camera').hidden = false;
  }

  function tokenFromValue(value) {
    const raw = String(value || '').trim();
    if (/^[0-9a-f]{64}$/i.test(raw)) return raw.toLowerCase();
    try {
      const url = new URL(raw);
      const token = url.searchParams.get('token') || '';
      return /^[0-9a-f]{64}$/i.test(token) ? token.toLowerCase() : '';
    } catch (_) { return ''; }
  }

  async function checkIn(value) {
    if (submitting) return;
    if (!user) { message('Please sign in to Hapn first.', 'error'); return; }
    const token = tokenFromValue(value);
    if (!token) { message('Enter or scan a valid current Hapn QR code.', 'error'); return; }
    submitting = true;
    stopCamera();
    $('checkin-submit').disabled = true;
    $('checkin-submit').textContent = 'Checking…';
    message('Verifying your registration and QR code…');
    try {
      const { data, error } = await sb.rpc('check_in_event_with_qr', { p_qr_token: token });
      if (error) {
        const text = String(error.message || '');
        if (/already checked in/i.test(text)) throw new Error('You are already checked in for this event.');
        if (/expired|attendance is closed|latest code/i.test(text)) throw new Error('This QR has expired. Ask the organiser to show the latest code.');
        if (/active hapn registration/i.test(text)) throw new Error('An active Hapn registration is required for this event.');
        if (/verified student|college-verified/i.test(text)) throw new Error('Complete college verification in your Hapn profile before check-in.');
        if (/only available to students/i.test(text)) throw new Error('This event is restricted to its college students.');
        throw new Error('Check-in could not be completed. Please scan the current QR again.');
      }
      const row = Array.isArray(data) ? data[0] : data;
      if (!row || !row.attendance_id) throw new Error('No check-in receipt was returned. Please try again.');
      $('qr-token').value = '';
      $('attendance-form').hidden = true;
      $('attendance-result').hidden = false;
      $('attendance-result').innerHTML = '<h2>Attendance confirmed</h2><p>' +
        escapeHtml(row.event_title || 'Hapn event') + '</p><p>Checked in ' +
        escapeHtml(new Date(row.checked_in_at).toLocaleString()) + '</p>';
      message('Your attendance has been recorded securely.', 'success');
    } catch (error) {
      message(error.message || 'Check-in failed. Please try again.', 'error');
    } finally {
      submitting = false;
      $('checkin-submit').disabled = false;
      $('checkin-submit').textContent = 'Confirm check-in';
    }
  }

  function escapeHtml(value) {
    return String(value).replace(/[&<>"']/g, (char) => ({
      '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'
    })[char]);
  }

  async function scanFrame() {
    if (!stream || !detector || submitting) return;
    const video = $('camera-preview');
    if (video.readyState >= 2) {
      try {
        const codes = await detector.detect(video);
        if (codes && codes.length && codes[0].rawValue) {
          $('qr-token').value = codes[0].rawValue;
          stopCamera();
          await checkIn(codes[0].rawValue);
          return;
        }
      } catch (_) {
        stopCamera();
        message('Camera scanning stopped. You can enter the code manually.', 'error');
        return;
      }
    }
    scanTimer = window.setTimeout(scanFrame, 250);
  }

  async function startCamera() {
    if (!window.BarcodeDetector || !navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      message('Camera QR scanning is not supported in this browser. Enter the code manually.');
      $('camera-note').textContent = 'Camera scanning is not available on this device. Paste the 64-character code below.';
      return;
    }
    try {
      detector = new BarcodeDetector({ formats: ['qr_code'] });
      stream = await navigator.mediaDevices.getUserMedia({
        audio: false,
        video: { facingMode: { ideal: 'environment' } }
      });
      const video = $('camera-preview');
      video.srcObject = stream;
      video.hidden = false;
      $('start-camera').hidden = true;
      $('stop-camera').hidden = false;
      await video.play();
      message('Point your camera at the organiser’s current QR code.');
      scanFrame();
    } catch (error) {
      stopCamera();
      message(error && error.name === 'NotAllowedError'
        ? 'Camera permission was denied. Enter the QR code manually instead.'
        : 'Could not start the camera. Enter the QR code manually instead.', 'error');
    }
  }

  async function init() {
    if (!sb) {
      $('attendance-auth-state').textContent = 'Hapn account service is unavailable. Please try again later.';
      return;
    }
    try {
      const { data, error } = await sb.auth.getUser();
      if (error) throw error;
      user = data && data.user;
    } catch (_) { user = null; }
    if (!user) {
      $('attendance-auth-state').innerHTML = 'Sign in with your Hapn account to continue. <a href="/login/?next=%2Fattendance%2F">Log in</a>';
      return;
    }
    $('attendance-auth-state').textContent = 'Signed in. Your verified student registration will be checked securely.';
    $('attendance-form').hidden = false;
    if (!window.BarcodeDetector) {
      $('start-camera').hidden = true;
      $('camera-note').textContent = 'Camera scanning is not available in this browser. Paste the 64-character code below.';
    }
    $('start-camera').addEventListener('click', startCamera);
    $('stop-camera').addEventListener('click', stopCamera);
    $('manual-checkin').addEventListener('submit', (event) => {
      event.preventDefault();
      checkIn($('qr-token').value);
    });
  }

  window.addEventListener('pagehide', stopCamera);
  init();
})();
