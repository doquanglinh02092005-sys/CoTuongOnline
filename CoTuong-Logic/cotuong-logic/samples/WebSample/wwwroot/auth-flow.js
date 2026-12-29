// MC-57: nối form đăng ký và màn hình OTP với API, rồi chuyển trang.
// Giao diện của nhóm (MC-54, MC-55) có thể import các hàm này thay cho hai trang mẫu.
const EMAIL_KEY = 'pendingEmail'; // sessionStorage: tải lại trang OTP vẫn nhập tiếp được
const OFFLINE = 'Không kết nối được máy chủ, vui lòng thử lại.';
const UNKNOWN = 'Có lỗi xảy ra, vui lòng thử lại.';

export const pendingEmail = () => sessionStorage.getItem(EMAIL_KEY);
export const clearPending = () => sessionStorage.removeItem(EMAIL_KEY);

export function maskEmail(email) {
  const at = email.indexOf('@');
  const name = email.slice(0, at);
  return name.slice(0, name.length > 2 ? 2 : 1) + '***' + email.slice(at);
}

async function post(url, body) {
  try {
    const response = await fetch(url, {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body)
    });
    const data = await response.json().catch(() => ({}));
    return { status: response.status, data };
  } catch {
    return { status: 0, data: { message: OFFLINE } };
  }
}

// Trả về { next: true } khi cần sang màn hình OTP, ngược lại là lỗi theo từng trường.
export async function register(form) {
  const { status, data } = await post('/api/auth/register', form);
  if (status === 200 || (status === 502 && data.email)) {
    sessionStorage.setItem(EMAIL_KEY, data.email);
    sessionStorage.setItem('otpNotice', status === 502 ? data.message + '. Bấm "Gửi lại mã".' : '');
    return { next: true };
  }
  if (Array.isArray(data.errors)) {
    const fields = {};
    for (const e of data.errors) fields[e.field] ??= e.message;
    return { next: false, fields };
  }
  return { next: false, fields: {}, message: data.message || UNKNOWN };
}

export async function verify(code) {
  const { status, data } = await post('/api/auth/verify-otp', { email: pendingEmail(), code });
  const done = status === 200 || data.status === 'AlreadyActivated';
  return { done, message: data.message || UNKNOWN };
}

export async function resend() {
  const { status, data } = await post('/api/auth/resend-otp', { email: pendingEmail() });
  return {
    sent: status === 200,
    message: data.message || UNKNOWN,
    wait: status === 200 ? 60 : data.retryAfterSeconds || 0
  };
}
