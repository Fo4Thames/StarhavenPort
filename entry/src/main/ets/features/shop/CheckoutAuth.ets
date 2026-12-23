/**
 * 结账前系统身份验证（UserAuth）：人脸/指纹优先，锁屏密码兜底。
 * 对齐安卓版「点付款先扫脸确认本人，再应用内跳官网付款」。
 * - 先 getAvailableStatus 逐个探 FACE/FINGERPRINT/PIN（ATL2），只把可用类型交给控件；
 *   人脸失败可在系统控件内切指纹/PIN（失败回退在系统侧完成）。
 * - 设备无任何可用验证（未录入/不支持/等级不支持）→ fallback=true，
 *   页面显式提示后由用户自选仍打开官网，不静默放行。
 * - 取消/不通过/锁定/超时 → fallback=false，停在购物车可重试，不放行。
 * 需 ohos.permission.ACCESS_BIOMETRIC（system_grant，module.json5 已声明）。
 */
import { userAuth } from '@kit.UserAuthenticationKit';

export interface CheckoutAuthOutcome {
  ok: boolean;
  code: number;
  message: string;
  /** 设备无可用验证时为 true，页面可显式回退；验证被取消/不通过为 false */
  fallback: boolean;
}

/** UserAuthResultCode → 决策。纯函数，mock 镜像同名逻辑。 */
export function checkoutAuthDecision(code: number): string {
  if (code === 12500000) { return 'proceed'; } // SUCCESS
  if (code === 12500005 || code === 12500006 || code === 12500010) {
    return 'fallback'; // 类型不支持 / 等级不支持 / 未录入凭据
  }
  return 'retry'; // 不通过/取消/超时/锁定/忙/通用错误：停留重试
}

/** UserAuthResultCode → 中文提示（带原码，禁止吞错误）。纯函数，mock 镜像。 */
export function checkoutAuthMessage(code: number): string {
  let text: string = '系统验证未完成';
  if (code === 12500000) { text = '验证通过'; }
  else if (code === 12500001) { text = '验证不通过，请重试'; }
  else if (code === 12500003 || code === 12500011) { text = '已取消验证，未前往付款'; }
  else if (code === 12500004) { text = '验证超时，请重试'; }
  else if (code === 12500005) { text = '设备不支持人脸/指纹验证'; }
  else if (code === 12500006) { text = '设备验证等级不足'; }
  else if (code === 12500007) { text = '系统验证忙，请稍后重试'; }
  else if (code === 12500009) { text = '验证已锁定，请用锁屏密码解锁后重试'; }
  else if (code === 12500010) { text = '未录入人脸/指纹/锁屏密码'; }
  else if (code === 12500013) { text = '锁屏密码已过期，请先更新锁屏密码'; }
  else if (code === 201) { text = '无生物验证权限（ACCESS_BIOMETRIC 未授予）'; }
  return text + '（code=' + code.toString() + '）';
}

function errorCode(e: Object): number {
  const be = e as Record<string, Object>;
  const code: Object | undefined = be['code'];
  return typeof code === 'number' ? code : 12500002;
}

function outcomeOf(code: number): CheckoutAuthOutcome {
  const decision: string = checkoutAuthDecision(code);
  return {
    ok: decision === 'proceed',
    code: code,
    message: checkoutAuthMessage(code),
    fallback: decision === 'fallback'
  };
}

/** 发起一次结账前验证。永不抛错，结果全在 outcome 里显式返回。 */
export async function authenticateCheckout(title: string = '确认是本人后前往官网付款'): Promise<CheckoutAuthOutcome> {
  const candidates: userAuth.UserAuthType[] = [
    userAuth.UserAuthType.FACE,
    userAuth.UserAuthType.FINGERPRINT,
    userAuth.UserAuthType.PIN
  ];
  const available: userAuth.UserAuthType[] = [];
  let lastCode: number = 12500010;
  for (const t of candidates) {
    try {
      userAuth.getAvailableStatus(t, userAuth.AuthTrustLevel.ATL2);
      available.push(t);
    } catch (e) {
      lastCode = errorCode(e as Object);
      if (lastCode === 201) {
        return outcomeOf(201); // 权限问题对所有类型一致，不再逐个探
      }
    }
  }
  if (available.length === 0) {
    const o: CheckoutAuthOutcome = outcomeOf(lastCode);
    o.fallback = true; // 无任何可用验证：显式回退由用户自选
    o.message = '设备无可用人脸/指纹/锁屏密码验证（code=' + lastCode.toString() + '）';
    return o;
  }
  const challenge: Uint8Array = new Uint8Array(16);
  for (let i = 0; i < challenge.length; i++) {
    challenge[i] = Math.floor(Math.random() * 256);
  }
  const authParam: userAuth.AuthParam = {
    challenge: challenge,
    authType: available,
    authTrustLevel: userAuth.AuthTrustLevel.ATL2
  };
  const widgetParam: userAuth.WidgetParam = {
    title: title
  };
  return new Promise<CheckoutAuthOutcome>(
    (resolve: (v: CheckoutAuthOutcome) => void) => {
      let settled: boolean = false;
      const finish = (code: number): void => {
        if (!settled) {
          settled = true;
          resolve(outcomeOf(code));
        }
      };
      try {
        const instance: userAuth.UserAuthInstance =
          userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult): void {
            finish(result.result);
          }
        });
        instance.start();
      } catch (e) {
        finish(errorCode(e as Object));
      }
    });
}
