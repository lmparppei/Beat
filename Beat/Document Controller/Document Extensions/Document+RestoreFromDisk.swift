//
//  Restore.swift
//  Beat macOS
//
//  Created by Lauri-Matti Parppei on 28.12.2026.
//  Copyright © 2026 Lauri-Matti Parppei. All rights reserved.
//

import Cocoa

/// Restore a document from disk when there are not changes made
extension Document {

	open override nonisolated func presentedItemDidChange() {
		super.presentedItemDidChange()
		
		DispatchQueue.main.async {
			// One write can send several notifications. Handle them once.
			if self.externalChangePending { return }
			self.externalChangePending = true
			self.autosaveTimer?.invalidate()
			
			self.reloadFromDiskWhenSettled(previous: nil)
		}
	}
	
	@objc func backupCurrentState() {
		let content = self.createDocumentFile()
		
		if let fileURL {
			let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileURL.lastPathComponent)
			FileManager.default.createFile(atPath: url.path, contents: content.data(using: .utf8))
			makeBackupIfPossible(at: url)
		}
	}
	
	/// Waits until the file's size and date stay the same for a moment, so a slow writer's half-written file is never loaded.
	func reloadFromDiskWhenSettled(previous: (modified: Date, size: UInt64)? = nil) {
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
			guard let url = self.fileURL,
				  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
				  let modified = attributes[.modificationDate] as? Date
			else {
				self.externalChangePending = false
				return
			}

			let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0

			guard let previous = previous, previous == (modified, size) else {
				self.reloadFromDiskWhenSettled(previous: (modified, size))
				return
			}

			self.externalChangePending = false
			self.reloadFromDiskIfSafe(modified: modified)
		}
	}

	@objc func reloadFromDiskIfSafe(modified: Date?) {
		// Never replace unsaved edits. If ANYTHING has changed since the file was saved, we'll cancel
		guard let fileURL, !self.documentIsLoading, !self.isDocumentEdited, !self.hasUnautosavedChanges else { return }

		// Our own saves also end up here, so only reload when the file on disk is newer than what we loaded
		if modified == nil || (self.fileModificationDate != nil && (modified ?? Date()).compare(self.fileModificationDate ?? Date()) != .orderedDescending) { return }

		// Back up the CURRENT state of document, not the on-disk one
		backupCurrentState()

		// Remember what was selected and scroll position
		self.editorValuesToRestore = [
			"selection": NSValue(range: self.selectedRange()),
			"scrollPosition": NSValue(point: self.getTextView().enclosingScrollView?.contentView.bounds.origin ?? NSPoint.zero)
		]

		// Read inside a coordinated read, so a writer that uses file coordination can never be halfway through
		var loadedDate: Date? = modified
		let coordinator = NSFileCoordinator(filePresenter: self)
		coordinator.coordinate(readingItemAt: fileURL, options: [], error: nil) { (newURL) in
			do {
				let date = try FileManager.default.attributesOfItem(atPath: newURL.path)[.modificationDate] as? Date
				loadedDate = date ?? loadedDate
				self.read(with: newURL, typeName: "fi.KAPITAN.fountain")
			} catch {
				Swift.print("Error reading file during coordination: \(error)") // Handle appropriately
			}
		}

		// Beat's revert does not call super, so record the date ourselves. Otherwise the next save warns.
		self.fileModificationDate = loadedDate ?? Date()
	}

	/// Restores the selection and scroll values when the file was changed outside of Beat (and didn't have unsaved changes)
	@objc func restoreEditorValuesAfterExternalChange() {
		guard let selValue = self.editorValuesToRestore?["selection"] as? NSValue else { return }
		guard let scrollValue = self.editorValuesToRestore?["scrollPosition"] as? NSValue else { return }

		let range = selValue.rangeValue
		self.setSelectedRange(range)
		
		self.textView?.enclosingScrollView?.contentView.scroll(to: scrollValue.pointValue)
		
		self.editorValuesToRestore = nil
	}
}
