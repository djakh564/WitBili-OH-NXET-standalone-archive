/**
 * 导航菜单组件
 *
 * 手表圆屏使用 Column 菜单替代底部 Tab。
 * NavPathStack 由父组件通过参数传入，用于页面跳转。
 */
import { ArcList, ArcListItem } from "@ohos.arkui.ArcList";
import { LengthMetrics } from "@kit.ArkUI";
import { UserCard } from "../model/UserCard";
import { VideoListPageParams } from "../pages/VideoListPage";
import { getCookieValue, getMyAccountInfo } from "../api/LoginApi";


@Component
export struct NavMenu {
  @StorageProp('FontOffset') fontOffset: number = 0;
  @StorageProp('AccentColor') accentColor: string = '#FB7299';
  @Consume('pageStack') pageStack: NavPathStack;

  build() {
    NavDestination() {
      ArcList({ initialIndex: 1 }) {
        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.discover_fill")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('推荐').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.navigateTo('Rcmd')
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.worldclock")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('动态').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.openAccountPage('DynamicListPage');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.magnifyingglass")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('搜索').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.navigateTo('SearchPage');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.person")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('个人').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.openAccountPage('UserDetailPage');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.envelope")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('私信').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.openAccountPage('MessageListPage');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.gearshape")).fontSize(20).fontColor([this.accentColor]).width(32)
            Text('设置').fontSize(17 + this.fontOffset).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.pageStack.replacePathByName('SettingsPage', undefined);
          })
        }

        ArcListItem() {
          Text('稍后再看').fontSize(17 + this.fontOffset).fontColor('#EEEEEE')
            .width('80%').padding(14).borderRadius(10).backgroundColor('#161616')
            .onClick(() => {
              this.openAccountPage('VideoListPage', new VideoListPageParams('watchLater', '稍后再看'));
            })
        }
        ArcListItem() {
          Text('观看历史').fontSize(17 + this.fontOffset).fontColor('#EEEEEE')
            .width('80%').padding(14).borderRadius(10).backgroundColor('#161616')
            .onClick(() => {
              this.openAccountPage('VideoListPage', new VideoListPageParams('history', '观看历史'));
            })
        }
      }
      .width('100%')
      .space(LengthMetrics.px(22))
      .opacity(0.8)
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
    }
    .width('100%')
    .height('100%')
    .hideBackButton(true)
    .hideTitleBar(true)
    .mode(NavDestinationMode.DIALOG)
    .systemTransition(NavigationSystemTransitionType.FADE)
    .backgroundBlurStyle(BlurStyle.BACKGROUND_THIN)
  }

  private checkingAccount: boolean = false;

  private async openAccountPage(target: string, params?: VideoListPageParams): Promise<void> {
    if (this.checkingAccount) {
      return;
    }
    if (!getCookieValue('SESSDATA')) {
      this.pageStack.replacePathByName('Login', undefined);
      return;
    }
    if (target !== 'UserDetailPage') {
      if (params) {
        this.pageStack.replacePathByName(target, params);
      } else {
        this.navigateTo(target);
      }
      return;
    }
    this.checkingAccount = true;
    try {
      const my = await getMyAccountInfo();
      const names = this.pageStack.getAllPathName();
      if (names[names.length - 1] !== 'Menu') {
        return;
      }
      if (!my) {
        this.getUIContext().getPromptAction().showToast({ message: '无法获取账号，请检查网络或登录状态' });
        return;
      }
      this.navigateTo(target, new UserCard(my.uname, '', my.mid));
    } finally {
      this.checkingAccount = false;
    }
  }

  private navigateTo(targetPageName: string, param?: Object) {
    const allPageNames = this.pageStack.getAllPathName();
    const stackSize = allPageNames.length;
    if (stackSize <= 1) {
      console.warn('[NavMenu] 页面不足，无法执行操作');
      return;
    }
    if (allPageNames[stackSize - 1] !== 'Menu') {
      return;
    }
    // 只替换弹出的菜单；回到已打开的栏目时复用原页面和滚动位置。
    if (allPageNames.includes(targetPageName)) {
      this.pageStack.popToName(targetPageName);
      return;
    }
    this.pageStack.replacePathByName(targetPageName, param);
  }
}
