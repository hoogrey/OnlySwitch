//
//  AboutView.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/12/11.
//

import Defines
import SwiftUI

struct AboutView: View {
    @StateObject var aboutVM = AboutVM()
    @Environment(\.openURL) private var openURL
    
    var body: some View {
        HStack {
            VStack {
                if aboutVM.isLocal {
                    Image("only_switch")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 100, height: 100)
                } else {
                    Image("only_switch")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 100, height: 100)
                        .onTapGesture {
                            if let url = URL(string: "https://onlyswitch.click") {
                                openURL(url)
                            }
                        }
                }
                Spacer().frame(height:44)
                if aboutVM.isLocal {
                    Text("Only Switch Local")
                        .fontWeight(.bold)
                        .font(.system(size: 30))
                    HStack {
                        Text(verbatim: "v\(SystemInfo.majorVersion as! String)")
                        Text("(Build \(SystemInfo.minorVersion as! String))")
                    }
                    .font(.footnote)
                    .foregroundColor(.gray)
                } else {
                    HStack(alignment:.bottom) {
                        Text("Only Switch")
                            .fontWeight(.bold)
                            .font(.system(size: 30))
                        Text("v\(SystemInfo.majorVersion as! String)")
                            .foregroundColor(Color(NSColor.lightGray))
                            .font(.system(size: 22))
                    }
                    Text("(Build \(SystemInfo.minorVersion as! String))")
                        .font(.footnote)
                        .foregroundColor(.gray)
                }
                HStack {
                    Text("Copyright @ 2021-2026 ")
                        .font(.system(size: 15))
                    if aboutVM.isLocal {
                        Text("Jacklandrin").font(.system(size: 15))
                    } else {
                        Link(destination: URL(string: "https://jacklandrin.github.io")!) {
                            Text("Jacklandrin").font(.system(size: 15))
                        }
                    }
                }
                HStack {
                    Link(destination: aboutVM.isLocal ? LocalReleaseClient.repositoryPage : URL(string: "https://github.com/jacklandrin/OnlySwitch")!) {
                        Text("GitHub")
                    }
                    if !aboutVM.isLocal && aboutVM.downloadCount > 0 {
                        Text("%@ downloads".localizeWithFormat(arguments: formatDownloadCount))
                    }
                }

                if !aboutVM.isLocal {
                    Link(destination: URL(string: "https://onlyswitch.click/#/privacy-policy")!) {
                        Text("Privacy Policy")
                    }

                    Link(destination:URL(string: "https://github.com/sponsors/jacklandrin")!) {
                        Text("Donation".localized())
                    }
                    .buttonStyle(.bordered)
                    .padding(3)

                    HStack {
                        Text("Join:".localized())
                            .font(.system(size: 15))
                        Link(destination: URL(string: "https://t.me/OnlySwitchforMac")!) {
                            Image("telegram")
                                .resizable()
                                .scaledToFit()
                                .frame(width: Layout.communitySize, height: Layout.communitySize)
                        }
                        Link(destination: URL(string: "https://discord.gg/UzSNpYdPZj")!) {
                            Image("discord")
                                .resizable()
                                .scaledToFit()
                                .frame(width: Layout.communitySize, height: Layout.communitySize)
                        }
                    }
                }
            }
            .offset(y:10)
            
            VStack {
                Text("Version History:".localized())
                    .fontWeight(.bold)
                    .padding(.top, 10)
                ScrollView {
                    if aboutVM.isLocal {
                        if !aboutVM.localHistoryLoaded {
                            ProgressView().progressViewStyle(.circular)
                        } else if aboutVM.updateHistoryList.isEmpty {
                            Text("No history available".localized())
                        }
                        ForEach(Array(aboutVM.updateHistoryList.enumerated()), id: \.offset) { _, info in
                            LazyHStack {
                                Text(verbatim: info)
                                    .frame(width: Layout.settingWindowWidth / 2 - 150, alignment: .leading)
                                Spacer()
                            }
                            Divider()
                        }.padding(.trailing, 10)
                    } else {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .isHidden(!aboutVM.updateHistoryInfo.isEmpty, remove: true)
                        ForEach(aboutVM.updateHistoryList,id:\.self) { info in
                            LazyHStack {
                                Text(LocalizedStringKey(info))
                                    .frame(width: Layout.settingWindowWidth / 2 - 150, alignment: .leading)
                                Spacer()
                            }
                            Divider()
                        }.padding(.trailing, 10)
                    }
                }.frame(width:Layout.settingWindowWidth / 2 - 140)
            }.padding(.leading, 70)
            
        }
        .onAppear {
            if !aboutVM.isLocal { aboutVM.requestReleases() }
        }
        .task {
            if aboutVM.isLocal && !aboutVM.localHistoryLoaded {
                await aboutVM.loadLocalHistory()
            }
        }
    }
    
    var formatDownloadCount:String {
        let number = NSNumber(value: aboutVM.downloadCount)
        let numberFormatter = NumberFormatter()
        numberFormatter.usesGroupingSeparator = true
        numberFormatter.groupingSeparator = ","
        numberFormatter.groupingSize = 3
        let format = numberFormatter.string(from: number)
        return format!
    }
}

#if DEBUG
struct AboutView_Previews: PreviewProvider {
    static var previews: some View {
        AboutView()
            .previewLayout(.fixed(width: Layout.settingWindowWidth, height: Layout.settingWindowHeight))
    }
}
#endif
