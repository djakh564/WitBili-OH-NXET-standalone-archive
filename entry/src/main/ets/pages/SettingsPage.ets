@Component
export struct SettingsPage {
  @Consume('pageStack') pageStack: NavPathStack;
  @StorageLink('FontOffset') fontOffset: number = 0;
  @StorageLink('AccentColor') accentColor: string = '#FB7299';
  @StorageLink('PureBlack') pureBlack: boolean = false;
  @StorageLink('PreferredQn') preferredQn: number = 80;
  @StorageLink('SaveSearchHistory') saveHistory: boolean = true;

  private readonly colors: string[] = ['#FB7299', '#63B3FF', '#58D4AC', '#C19BFF'];
  private readonly colorNames: string[] = ['樱花粉', '晴空蓝', '薄荷绿', '丁香紫'];
  private readonly qualities: number[] = [16, 32, 64, 80];
  private readonly qualityNames: string[] = ['360P', '480P', '720P', '1080P'];

  @Builder
  preference(label: string, value: () => string, change: () => void) {
    ListItem() {
      Column({ space: 3 }) {
        Text(label).fontSize(15 + this.fontOffset).fontColor('#EEEEEE')
        Text(value()).fontSize(13 + this.fontOffset).fontColor(this.accentColor)
      }
      .width('100%')
      .padding({ top: 9, bottom: 9 })
      .borderRadius(22)
      .backgroundColor('#161616')
      .onClick(change)
    }
  }

  build() {
    NavDestination() {
      Column() {
        List({ space: 7 }) {
          ListItem() {
            Text('设置').fontWeight(FontWeight.Medium).fontSize(17 + this.fontOffset)
              .fontColor('#EEEEEE').textAlign(TextAlign.Center).width('100%')
              .padding({ top: 22 })
          }
          ListItem() {
            Text('轻点选项切换，自动保存').fontSize(12 + this.fontOffset)
              .fontColor('#BBBBBB').textAlign(TextAlign.Center).width('100%')
          }
          this.preference('字体大小', () => this.fontOffset === 0 ? '标准' : (this.fontOffset > 0 ? '大' : '小'), () => {
            this.fontOffset = this.fontOffset === 0 ? 2 : (this.fontOffset > 0 ? -1 : 0);
          })
          this.preference('主题色', () => this.colorNames[this.colors.indexOf(this.accentColor)] || '樱花粉', () => {
            this.accentColor = this.colors[(this.colors.indexOf(this.accentColor) + 1) % this.colors.length];
          })
          this.preference('纯黑背景', () => this.pureBlack ? '已开启' : '已关闭', () => {
            this.pureBlack = !this.pureBlack;
          })
          this.preference('首选清晰度', () => this.qualityNames[this.qualities.indexOf(this.preferredQn)] || '1080P', () => {
            this.preferredQn = this.qualities[(this.qualities.indexOf(this.preferredQn) + 1) % this.qualities.length];
          })
          this.preference('保存搜索记录', () => this.saveHistory ? '已开启' : '已暂停，保留旧记录', () => {
            this.saveHistory = !this.saveHistory;
          })
          ListItem() {
            Text('返回').fontSize(15 + this.fontOffset).fontColor(this.accentColor)
              .width('100%').textAlign(TextAlign.Center).padding(12)
              .onClick(() => { this.pageStack.pop(); })
          }
          ListItem() {
            Column().height(64)
          }
        }
        .width('76%').height('100%')
        .focusable(true).focusOnTouch(true).defaultFocus(true)
      }
      .width('100%').height('100%').borderRadius('50%').clip(true)
    }
    .width('100%').height('100%')
    .hideBackButton(true).hideTitleBar(true)
    .backgroundColor(Color.Black)
    .backgroundImage(this.pureBlack ? '' : $r('app.media.oobe'))
  }
}
