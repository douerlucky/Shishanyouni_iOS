import SwiftUI

struct LibraryCatalogSearchView: View
{
    @StateObject private var model = LibraryCatalogSearchModel()

    var body: some View
    {
        ZStack
        {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 16)
            {
                Picker("检索方式", selection: $model.searchType)
                {
                    Text("任意词").tag(SearchType.anyWord)
                    Text("书名").tag(SearchType.title)
                    Text("作者").tag(SearchType.author)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                ScrollView
                {
                    if model.isLoading
                    {
                        ProgressView("正在检索馆藏…")
                            .padding(.top, 48)
                    }
                    else if let errorMessage = model.errorMessage
                    {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                            .padding(.top, 48)
                    }
                    else if model.hasSearched && model.bookList.isEmpty
                    {
                        Text("尚未找到任何书籍")
                            .foregroundStyle(.secondary)
                            .padding(.top, 48)
                    }
                    else
                    {
                        LazyVStack(spacing: 12)
                        {
                            ForEach(model.bookList)
                            { book in
                                NavigationLink
                                {
                                    LibraryCategoryDetailView(rd: book.rd, no: book.no)
                                }
                                label:
                                {
                                    CategoryCard(
                                        title: book.name,
                                        author: book.author,
                                        information: book.publish
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                            if model.isLoadingNextPage
                            {
                                ProgressView("正在加载更多…")
                                    .padding(.vertical)
                            }
                            else if model.loadMoreError != nil
                            {
                                Button("加载失败，点此重试")
                                {
                                    model.loadNextPage()
                                }
                                .padding(.vertical)
                            }
                            else if model.canLoadNextPage
                            {
                                Color.clear
                                    .frame(height: 1)
                                    .onAppear
                                    {
                                        model.loadNextPage()
                                    }
                            }
                        }
                        .padding()
                    }
                }
            }
        }
        .navigationTitle("馆藏检索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        // 使用系统搜索栏：iOS 26 会自动采用液态玻璃外观。
        .searchable(
            text: $model.keyword,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "输入书名、作者或关键词"
        )
        .onSubmit(of: .search)
        {
            model.search()
        }
    }
}

#Preview
{
    NavigationStack
    {
        LibraryCatalogSearchView()
    }
}
