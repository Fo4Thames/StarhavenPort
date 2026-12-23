/**
 * 机库解析器自检：自造脱敏样例 HTML（不含真实账号数据），
 * 结构按原版选择器语义仿造。真机联调时先跑 runHangarParserSelfCheck()，
 * 再用真实页面校准锚点。返回失败项列表，空数组=全过。
 */
import { parseHangarPage, parseTotalPages, priceToCents, parseInsurance } from './HangarParser';
import { HangarSubItem } from '../../models/Models';

const SAMPLE_HTML: string = `
<div class="list-items">
  <div class="row">
    <div class="image" style="background-image:url('/media/ship-a.jpg');"></div>
    <input class="js-pledge-id" value="1001"/>
    <input class="js-pledge-value" value="$45.00 USD"/>
    <input class="js-pledge-name" value="Aurora MR Starter Pack"/>
    <div class="availability">In Hangar</div>
    <div class="date-col">Created:\nJanuary 01, 2024</div>
    <a class="shadow-button js-gift">Gift</a>
    <a class="shadow-button js-reclaim">Reclaim</a>
    <div class="title">Aurora MR</div>
    <div class="title">Lifetime Insurance</div>
    <div class="with-images extra">
      <div class="item featured">
        <div class="image hero" style="background-image:url('https://cdn.example.com/a.jpg');"></div>
        <div class="title">Aurora MR</div>
        <div class="kind">Ship</div>
        <div class="liner">Starter</div>
      </div>
      <div data-x="1" class='item paint-item'>
        <div style='background-image: url("//cdn.example.com/paint.jpg")' class='image'></div>
        <div class='title'>Aurora MR - Test Paint</div>
        <div class='kind'>Paint</div>
      </div>
      <div class="item">
        <div class="image"><img data-src="/media/digital-download.jpg"/></div>
        <div class="title">Star Citizen Digital Download</div>
        <div class="kind">Game</div>
      </div>
      <div class="item">
        <div class="image" style="background-image:url(&quot;/media/lti.jpg&quot;);"></div>
        <div class="title">Lifetime Insurance</div>
        <div class="kind">Insurance</div>
      </div>
    </div>
  </div>
  <div class="row">
    <input class="js-pledge-id" value="1002"/>
    <input class="js-pledge-value" value="5000 UEC"/>
    <input class="js-pledge-name" value="Syulen"/>
    <div class="availability">In Hangar</div>
    <div class="date-col">Created:\nNovember 15, 2023</div>
    <div class="title">Syulen</div>
    <div class="title">120 Month Insurance</div>
  </div>
  <div class="row">
    <input class="js-pledge-id" value="bad-id"/>
  </div>
</div>
<a class="raquo btn" href="/account/pledges?page=3">»</a>`;

export function runHangarParserSelfCheck(): string[] {
  const failures: string[] = [];
  const check = (name: string, cond: boolean): void => {
    if (!cond) {
      failures.push(name);
    }
  };

  check('totalPages=3', parseTotalPages(SAMPLE_HTML) === 3);
  check('totalPages default 1', parseTotalPages('<html></html>') === 1);
  check('price cents', priceToCents('$1,234.56 USD') === 123456);
  check('price UEC=0', priceToCents('5000 UEC') === 0);
  check('insurance LTI', parseInsurance('Ship#Lifetime Insurance') === 'LTI');
  check('insurance 120M=10Y', parseInsurance('Ship#120 Month Insurance') === '10Y');
  check('insurance 6M', parseInsurance('Ship#6 Month Insurance') === '6M');

  const result = parseHangarPage(SAMPLE_HTML, 1);
  check('items=2', result.items.length === 2);
  check('skipped>=1', result.skipped >= 1);
  if (result.items.length >= 2) {
    const a = result.items[0];
    check('a.id', a.id === 1001);
    check('a.name', a.name === 'Aurora MR Starter Pack');
    check('a.price', a.price === 4500);
    check('a.image absolute', a.image === 'https://robertsspaceindustries.com/media/ship-a.jpg');
    check('a.canGift', a.canGift);
    check('a.canReclaim', a.canReclaim);
    check('a.insurance LTI', a.insurance === 'LTI');
    check('a.subItems', a.items.length === 4 && a.items[0].title === 'Aurora MR');
    check('a.subItem paint image', a.items[1].image === 'https://cdn.example.com/paint.jpg');
    check('a.subItem digital image',
      a.items[2].image === 'https://robertsspaceindustries.com/media/digital-download.jpg');
    check('a.subItem insurance image',
      a.items[3].image === 'https://robertsspaceindustries.com/media/lti.jpg');
    check('a.subItem packageId', a.items.every((sub: HangarSubItem) => sub.packageId === 1001));
    const b = result.items[1];
    check('b.id', b.id === 1002);
    check('b.price UEC', b.price === 0);
    check('b.insurance 10Y', b.insurance === '10Y');
  }
  return failures;
}
