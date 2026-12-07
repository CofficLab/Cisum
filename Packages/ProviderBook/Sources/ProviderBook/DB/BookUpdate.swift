import Foundation
import OSLog

extension BookDB {
    /// 重新建立父子关系并按磁盘现状重算 childCount。
    ///
    /// 抛错而不是只记日志：调用方要据此决定是否发布「同步成功」，
    /// 父书籍元数据没落盘就不能算同步完成。
    public func updateBookParent(verbose: Bool = false) throws {
        if verbose {
            os_log("\(self.t)UpdateBookParent start(\(self.getBookCount()))")
        }

        try context.enumerate(BookModel.descriptorOfNeedUpdateParent(), block: { book in
            guard let parentBookURL = book.parentBookURL else { return }
            book.parent = try context.fetch(BookModel.descriptorOf(parentBookURL)).first
        })

        try context.save()

        if verbose {
            os_log("\(self.t)UpdateBookParent done")
        }

        try self.updateChildCount()
    }

    func updateChildCount() throws {
        try context.enumerate(BookModel.descriptorAll, block: { book in
            book.childCount = BookModel.playableChildCount(for: book.url)
        })

        try context.save()

        if Self.verbose {
            os_log("\(self.t)UpdateChildCount done")
        }
    }
    
//    func updateOnInserted(_ urls: [URL], verbose: Bool = false) {
//        for url in urls {
//            if let book = self.findBook(url), book.parent == nil {
//                // 更新Parent
//                guard let parentURL = book.parentURL else {
//                    if verbose {
//                        os_log("\(self.t)UpdateBookParent for \(book.title) ignore because of no parentURL")
//                    }
//
//                    return
//                }
//
//                let parent = self.findBook(parentURL)
//                book.parent = parent
//
//                // 更新Children
//                do {
//                    try context.enumerate(Book.descriptorOfParentBookURL(url), block: { item in
//                        item.parent = book
//                    })
//                } catch {
//                    os_log(.error, "\(error.localizedDescription)")
//                }
//            }
//        }
//
//        do {
//            try context.save()
//            
//            if verbose {
//                os_log("\(self.t)UpdateOnInserted(\(urls.count) done")
//            }
//        } catch {
//            os_log(.error, "\(error.localizedDescription)")
//        }
//    }
//
//    func updateOnInserted(_ url: URL) {
//        guard let book = findBook(url) else {
//            return
//        }
//
//        if book.parent == nil {
//            updateParent(book)
//        }
//
//        do {
//            try context.enumerate(Book.descriptorOfParentBookURL(url), block: { item in
//                item.parent = book
//            })
//
//            try context.save()
//        } catch {
//            os_log(.error, "\(error.localizedDescription)")
//        }
//    }
//
    func updateParent(_ book: BookModel, verbose: Bool = false) {
        guard let parentURL = book.parentBookURL else {
            if verbose {
                os_log("\(self.t)UpdateBookParent for \(book.bookTitle) ignore because of no parentURL")
            }

            return
        }

        let parent = findBook(url: parentURL)
        book.parent = parent

        if verbose {
            os_log("\(self.t)UpdateBookParent for \(book.bookTitle) with \(parent?.bookTitle ?? "nil")")
        }

        do {
            try context.save()
        } catch {
            os_log(.error, "\(error.localizedDescription)")
        }
    }

    public func updateBookCover(bookURL: URL, coverData: Data) {
        let verbose = false
        guard let book = findBook(url: bookURL) else {
            if verbose {
                os_log("Failed to find book at URL: \(bookURL)")
            }
            return
        }
        
        do {
            book.coverData = coverData
            book.hasGetCover = true
            
            try context.save()
            
            if verbose {
                os_log("\(self.t)Successfully updated cover for book: \(book.bookTitle)")
            }
        } catch {
            os_log(.error, "\(self.t)Failed to update book cover: \(error.localizedDescription)")
        }
    }
    
    public func updateBookSetNoCover(bookURL: URL) {
        let verbose = false
        guard let book = findBook(url: bookURL) else {
            if verbose {
                os_log("Failed to find book at URL: \(bookURL)")
            }
            return
        }
        
        do {
            book.hasGetCover = true
            
            try context.save()
        } catch {
            os_log(.error, "Failed to update book cover: \(error.localizedDescription)")
        }
    }
}