import { DynamicSection } from "../components/DynamicSection";

@Component
export struct DynamicListPage {
  @StorageProp('FontOffset') fontOffset: number = 0;
  @StorageProp('AccentColor') accentColor: string = '#FB7299';
  @StorageProp('PureBlack') pureBlack: boolean = false;
  @Consume('pageStack') pageStack: NavPathStack;

  build() {
    NavDestination() {
      this.HeaderBar()
      DynamicSection({ mid: 0 })
    }
    .height('100%')
    .width('100%')
    .backgroundColor(Color.Black)
    .backgroundImage(this.pureBlack ? '' : $r('app.media.oobe'))
    .title("QRCodeView")
    .hideBackButton(true)
    .hideTitleBar(true)
  }

  @Builder
  HeaderBar() {
    Row() {
      Row() {
        Circle().width(8).height(8).fill(this.accentColor)
        Text('动态').fontSize(16 + this.fontOffset).fontColor('#EEEEEE')
          .fontWeight(FontWeight.Medium).margin({ left: 4 })
      }
      .onClick(() => {
        this.showNavMenu();
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ top: 8, bottom: 4 })
    .justifyContent(FlexAlign.Center)
  }

  private showNavMenu(): void {
    this.pageStack.pushPath({ name: 'Menu' });
  }
}